-- A place's rating now follows its users' published reviews, and an admin
-- can still set it by hand.
--
-- locations.accessibility_score stays the number the app shows. It is now
-- worked out by the database, never written directly:
--   score_override (set by an admin)  if there is one,
--   else user_rating_avg (mean of Published reviews' stars),
--   else 0 ("not rated yet", as before).
-- user_rating_avg and user_rating_count are refreshed whenever a review is
-- added, edited, published, held, hidden or deleted.

-- 1. Columns -----------------------------------------------------------------
alter table public.locations
  add column if not exists user_rating_avg numeric(3, 2),
  add column if not exists user_rating_count integer not null default 0,
  add column if not exists score_override numeric(3, 2)
    constraint locations_score_override_range
      check (score_override is null or score_override between 0 and 5);

comment on column public.locations.score_override is
  'Rating set by an admin. Null: the rating follows users'' published reviews.';
comment on column public.locations.user_rating_avg is
  'Mean star rating of Published reviews, kept up to date by a trigger.';
comment on column public.locations.user_rating_count is
  'Number of Published reviews, kept up to date by a trigger.';

create index if not exists reviews_location_id_idx
  on public.reviews (location_id);

-- 2. Keep the ratings admins already typed in --------------------------------
-- Places with a score today keep it as an admin rating; an admin can switch
-- any of them to "Users' average" in the admin app. Only on the first run:
-- once the trigger below exists, scores > 0 may be users' averages.
do $$
begin
  if not exists (
    select 1 from pg_trigger
    where tgname = 'locations_compute_score'
      and tgrelid = 'public.locations'::regclass
  ) then
    update public.locations
    set score_override = least(greatest(accessibility_score, 0), 5)
    where score_override is null
      and accessibility_score > 0;
  end if;
end;
$$;

-- 3. Work the score out on every insert and update of a place ---------------
-- Security definer: reviews' row-level security would otherwise let a user
-- see only their own review when their action fires this.
create or replace function public.locations_compute_score()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  select round(avg(r.rating)::numeric, 2), count(*)::integer
    into new.user_rating_avg, new.user_rating_count
  from public.reviews r
  where r.location_id = new.location_id
    and r.review_status = 'Published';

  new.accessibility_score :=
    coalesce(new.score_override, new.user_rating_avg, 0);
  return new;
end;
$$;

revoke all on function public.locations_compute_score()
  from public, anon, authenticated;

drop trigger if exists locations_compute_score on public.locations;
create trigger locations_compute_score
  before insert or update on public.locations
  for each row execute function public.locations_compute_score();

-- 4. Refresh a place when its reviews change ---------------------------------
-- The no-op update fires locations_compute_score, which recounts.
create or replace function public.reviews_refresh_location_score()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    update public.locations
    set user_rating_count = user_rating_count
    where location_id = old.location_id;
  end if;

  if tg_op = 'INSERT'
     or (tg_op = 'UPDATE' and new.location_id is distinct from old.location_id)
  then
    update public.locations
    set user_rating_count = user_rating_count
    where location_id = new.location_id;
  end if;

  return null;
end;
$$;

revoke all on function public.reviews_refresh_location_score()
  from public, anon, authenticated;

drop trigger if exists reviews_refresh_location_score on public.reviews;
create trigger reviews_refresh_location_score
  after insert or delete or update of rating, review_status, location_id
  on public.reviews
  for each row execute function public.reviews_refresh_location_score();

-- 5. Fill in every place's average now ---------------------------------------
update public.locations
set user_rating_count = user_rating_count;

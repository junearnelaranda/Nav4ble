-- NavAble's scan workflow, end to end:
--   1. A user uploads a photo (images, reports).
--   2. The AI detects a feature (ai_results, Needs Verification), e.g. a
--      ramp at 36% confidence.
--   3. An admin checks the photo and the AI result on the AI Verification
--      page and confirms (Detected) or rejects (Not Detected) it.
--   4. NEW: a confirmed detection adds the feature to the photo's place
--      (location_features), so the app shows it once the place is Verified.
--
-- Reopening a confirmed result, or changing it to Not Detected, takes the
-- feature off the place again, but only if this confirmation added it.
-- Features an admin added or edited by hand are never removed here.

-- 1. Which feature each AI label stands for ---------------------------------
alter table public.accessibility_features
  add column if not exists ai_label text;

create unique index if not exists accessibility_features_ai_label_key
  on public.accessibility_features (lower(ai_label));

comment on column public.accessibility_features.ai_label is
  'Class name the AI model reports for this feature (e.g. ramp). A confirmed detection adds this feature to the place.';

update public.accessibility_features f
set ai_label = m.label
from (values
  ('ramp', 'wheelchair ramp'),
  ('elevator', 'elevator'),
  ('accessible_entrance', 'accessible entrance'),
  ('accessible_restroom', 'accessible restroom'),
  ('tactile', 'tactile paving')
) as m(label, feature)
where lower(f.feature_name) = m.feature
  and f.ai_label is null
  and not exists (
    select 1 from public.accessibility_features other
    where lower(other.ai_label) = m.label
  );

-- 2. Remember which confirmation added a place's feature --------------------
alter table public.location_features
  add column if not exists source_result_id uuid
    references public.ai_results (result_id) on delete set null;

comment on column public.location_features.source_result_id is
  'The confirmed AI result that added this feature. Null when an admin added it by hand.';

create index if not exists location_features_source_result_id_idx
  on public.location_features (source_result_id);

-- 3. Helpers -----------------------------------------------------------------
-- The feature an AI label stands for: its ai_label, else a feature named
-- like the label ("accessible_entrance" -> "Accessible entrance").
create or replace function public.feature_for_ai_label(label text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select f.feature_id
  from public.accessibility_features f
  where lower(f.ai_label) = lower(trim(label))
     or lower(f.feature_name) = lower(replace(trim(label), '_', ' '))
  order by (lower(f.ai_label) = lower(trim(label))) desc nulls last
  limit 1;
$$;

-- Only the trigger below (which runs as the owner) needs it.
revoke all on function public.feature_for_ai_label(text)
  from public, anon, authenticated;

-- 4. Publish on confirm, withdraw on reopen ----------------------------------
create or replace function public.ai_result_publish_feature()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  was_confirmed boolean :=
    tg_op = 'UPDATE' and old.verified and old.detection_status = 'Detected';
  is_confirmed boolean := new.verified and new.detection_status = 'Detected';
  place uuid;
  feature uuid;
  other uuid;
begin
  if is_confirmed = was_confirmed then
    return null;
  end if;

  select i.location_id into place
  from public.images i
  where i.image_id = new.image_id;
  feature := public.feature_for_ai_label(new.detected_feature);
  if place is null or feature is null then
    return null;
  end if;

  if is_confirmed then
    -- New: add it. Already listed: refresh who verified it and when, but
    -- leave a feature an admin marked unavailable (e.g. broken) as it is.
    insert into public.location_features as lf
      (location_id, feature_id, availability, verified_at, verified_by,
       remarks, source_result_id)
    values
      (place, feature, true, now(), (select auth.uid()),
       'Confirmed from an AI-detected photo', new.result_id)
    on conflict (location_id, feature_id) do update
      set verified_at = excluded.verified_at,
          verified_by = coalesce(excluded.verified_by, lf.verified_by)
      where lf.availability;
  else
    -- Withdrawn: if another confirmed photo shows the same feature there,
    -- it keeps the feature; otherwise the feature this result added goes.
    select r.result_id into other
    from public.ai_results r
    join public.images i on i.image_id = r.image_id
    where r.result_id <> new.result_id
      and r.verified
      and r.detection_status = 'Detected'
      and i.location_id = place
      and public.feature_for_ai_label(r.detected_feature) = feature
    limit 1;

    if other is not null then
      update public.location_features
      set source_result_id = other
      where source_result_id = new.result_id;
    else
      delete from public.location_features
      where source_result_id = new.result_id;
    end if;
  end if;

  return null;
end;
$$;

revoke all on function public.ai_result_publish_feature()
  from public, anon, authenticated;

drop trigger if exists ai_result_publish_feature on public.ai_results;
create trigger ai_result_publish_feature
  after update of verified, detection_status on public.ai_results
  for each row execute function public.ai_result_publish_feature();

-- 5. Results confirmed before this migration ---------------------------------
-- Places that already list the feature keep their row unchanged.
insert into public.location_features
  (location_id, feature_id, availability, verified_at, remarks,
   source_result_id)
select distinct on (i.location_id, public.feature_for_ai_label(r.detected_feature))
  i.location_id,
  public.feature_for_ai_label(r.detected_feature),
  true,
  r.analyzed_at,
  'Confirmed from an AI-detected photo',
  r.result_id
from public.ai_results r
join public.images i on i.image_id = r.image_id
where r.verified
  and r.detection_status = 'Detected'
  and i.location_id is not null
  and public.feature_for_ai_label(r.detected_feature) is not null
order by i.location_id, public.feature_for_ai_label(r.detected_feature), r.analyzed_at
on conflict (location_id, feature_id) do nothing;

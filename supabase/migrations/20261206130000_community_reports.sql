-- Community photos: a place's verified reports, each with the photos an
-- admin published and the contributor's comment, shown like reviews.
--
-- images.report_id links every photo of a report (reports.image_id only
-- holds the first). No foreign key: the app inserts the photos before the
-- report. Older photos have no report_id and are found through image_id.

alter table public.images
  add column if not exists report_id uuid;

comment on column public.images.report_id is
  'The report this photo was submitted with. Set by the app.';

create index if not exists images_report_id_idx
  on public.images (report_id);

-- Verified reports at a verified place, newest first, with at least one
-- published photo. Photos follow get_place_photos's rule: published by an
-- admin (is_public) and stored in location-photos, which only admins can
-- write to. Contributors show as "First L.", never ids, full names or
-- emails. Resolved reports are left out: they show a fixed problem.
create or replace function public.get_place_community_reports(place uuid)
returns table (
  report_id text,
  created_at timestamptz,
  report_type text,
  description text,
  contributor text,
  photo_urls text[]
)
language sql
stable
security definer
set search_path to ''
as $$
  select
    r.report_id::text,
    r.created_at,
    r.report_type::text,
    r.description::text,
    coalesce(
      nullif(
        trim(
          concat_ws(
            ' ',
            nullif(trim(p.first_name), ''),
            case
              when nullif(trim(p.last_name), '') is not null
                then left(trim(p.last_name), 1) || '.'
            end
          )
        ),
        ''
      ),
      'NavAble user'
    ) as contributor,
    array_agg(i.image_url::text order by i.upload_date, i.image_id)
      as photo_urls
  from public.reports r
  join public.locations l on l.location_id = r.location_id
  join public.images i
    on i.user_id = r.user_id
   and (
     i.report_id::text = r.report_id::text
     or i.image_id = r.image_id
   )
  left join public.user_profiles p on p.user_id = r.user_id
  where r.location_id = place
    and r.status = 'Verified'
    and l.verification_status = 'Verified'
    and i.upload_status = 'Uploaded'
    and i.is_public
    and i.image_url like 'https://%/storage/v1/object/public/location-photos/%'
  group by r.report_id, r.created_at, r.report_type, r.description,
    p.first_name, p.last_name
  having count(i.image_id) > 0
  order by r.created_at desc
  limit 50;
$$;

revoke all on function public.get_place_community_reports(uuid) from public;
grant execute on function public.get_place_community_reports(uuid)
  to anon, authenticated;

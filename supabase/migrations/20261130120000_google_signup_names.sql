-- Google sign-in sends one "full_name" instead of first_name and last_name.
-- Use it for new profiles, so Google users don't get the first part of their
-- email address as their public name. Email sign-up works as before.
create or replace function public.handle_new_navable_user()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_first_name text;
  v_last_name text;
  v_full_name text;
begin
  v_first_name := left(trim(coalesce(new.raw_user_meta_data ->> 'first_name', '')), 50);
  v_last_name  := left(trim(coalesce(new.raw_user_meta_data ->> 'last_name', '')), 50);

  if v_first_name = '' then
    v_full_name := regexp_replace(
      trim(coalesce(
        nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
        new.raw_user_meta_data ->> 'name',
        ''
      )),
      '\s+', ' ', 'g'
    );
    v_first_name := left(split_part(v_full_name, ' ', 1), 50);
    if v_last_name = '' and position(' ' in v_full_name) > 0 then
      v_last_name := left(substr(v_full_name, position(' ' in v_full_name) + 1), 50);
    end if;
  end if;

  -- Accounts created in the Supabase dashboard carry no names. Instead of
  -- rejecting them, use the part of the email before "@" as the first name
  -- and leave the last name empty; it can be filled in later (admin Settings page).
  if v_first_name = '' then
    v_first_name := left(coalesce(nullif(split_part(coalesce(new.email, ''), '@', 1), ''), 'NavAble user'), 50);
  end if;

  insert into public.users (
    user_id, email, role, account_status, created_at, updated_at
  ) values (
    new.id,
    new.email,
    'User',
    'Active',
    coalesce(new.created_at, now()),
    now()
  );

  insert into public.user_profiles (
    user_id, first_name, last_name
  ) values (
    new.id,
    v_first_name,
    v_last_name
  );

  return new;
end;
$function$;

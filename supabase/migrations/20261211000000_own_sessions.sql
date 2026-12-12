-- Each person lists and ends their own sign-ins (the Coffee app's Account screen).
--
-- The four public functions are what PostgREST serves at /rest/v1/rpc/<name>. They run as their
-- owner (security definer) because the auth schema is not exposed, and each one acts only on
-- auth.sessions rows whose user_id is the caller's auth.uid(). A caller whose own session is gone,
-- past not_after, or someone else's is refused with insufficient_privilege (42501).
--
-- Device names live in private.session_names, keyed by session: Auth owns auth.sessions, and
-- deleting a session deletes its name and (Auth's own cascade) its refresh tokens.

create schema private;
revoke all on schema private from public, anon, authenticated;

-- 1 to 64 characters, none of them control characters or bidi overrides and isolates.
create function private.is_device_name(name text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select name is not null
     and name ~ '^[^[:cntrl:]\u0001-\u001f\u007f-\u009f‎‏‪-‮⁦-⁩]{1,64}$'
$$;

create table private.session_names (
  session_id uuid primary key references auth.sessions (id) on delete cascade,
  user_id uuid not null,
  name text not null check (private.is_device_name(name))
);
alter table private.session_names enable row level security;
revoke all on private.session_names from public, anon, authenticated;

-- The caller's own live session, from the access token's session_id claim.
create function private.caller_session()
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  caller uuid;
begin
  select s.id into caller
    from auth.sessions s
   where s.id = nullif(auth.jwt() ->> 'session_id', '')::uuid
     and s.user_id = auth.uid()
     and (s.not_after is null or s.not_after > now());
  if caller is null then
    raise exception 'This sign-in has ended' using errcode = 'insufficient_privilege';
  end if;
  return caller;
end
$$;

revoke execute on function private.is_device_name(text) from public, anon, authenticated;
revoke execute on function private.caller_session() from public, anon, authenticated;

-- The caller's live sessions, newest last use first. last_used is Unix seconds: refreshed_at is
-- a UTC timestamp without time zone, and moves on each token refresh.
create function public.my_sessions()
returns table (id uuid, name text, last_used bigint, this_device boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := private.caller_session();
begin
  return query
    select s.id,
           n.name,
           extract(epoch from greatest(s.refreshed_at at time zone 'UTC', s.updated_at, s.created_at))::bigint,
           s.id = me
      from auth.sessions s
      left join private.session_names n on n.session_id = s.id
     where s.user_id = auth.uid()
       and (s.not_after is null or s.not_after > now())
     order by 3 desc;
end
$$;

-- Names the caller's own session, replacing any earlier name.
create function public.name_my_session(name text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  me uuid := private.caller_session();
begin
  if not private.is_device_name(name_my_session.name) then
    raise exception 'A device name is 1 to 64 characters, with no control characters'
      using errcode = 'invalid_parameter_value';
  end if;
  insert into private.session_names (session_id, user_id, name)
  values (me, auth.uid(), name_my_session.name)
  on conflict (session_id) do update set name = excluded.name;
end
$$;

-- Ends one of the caller's other sessions. Someone else's id, the caller's own, or one already
-- gone changes nothing and answers the same.
create function public.end_my_session(id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  me uuid := private.caller_session();
begin
  delete from auth.sessions s
   where s.id = end_my_session.id
     and s.user_id = auth.uid()
     and s.id <> me;
end
$$;

-- Ends every session of the caller's but this one.
create function public.end_my_other_sessions()
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  me uuid := private.caller_session();
begin
  delete from auth.sessions s
   where s.user_id = auth.uid()
     and s.id <> me;
end
$$;

-- Supabase's default privileges grant anon execute on new public functions, so revoking from
-- public alone is not enough.
revoke execute on function public.my_sessions() from public, anon;
revoke execute on function public.name_my_session(text) from public, anon;
revoke execute on function public.end_my_session(uuid) from public, anon;
revoke execute on function public.end_my_other_sessions() from public, anon;
grant execute on function public.my_sessions() to authenticated;
grant execute on function public.name_my_session(text) to authenticated;
grant execute on function public.end_my_session(uuid) to authenticated;
grant execute on function public.end_my_other_sessions() to authenticated;

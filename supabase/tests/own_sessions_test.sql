-- Tests for the own_sessions migration. Run the whole file in one go as postgres (the Supabase
-- connector's execute_sql); it rolls itself back. Every check raises on failure, so reaching the
-- final select means every check passed. The users and sessions are made up.
--
-- A = person A, sessions A1 (the caller), A2 (older), A3 (past not_after), A4 (added later).
-- B = person B, session B1.

begin;

insert into auth.users (id) values
  ('00000000-0000-4000-8000-00000000000a'),
  ('00000000-0000-4000-8000-00000000000b');

insert into auth.sessions (id, user_id, created_at, updated_at, refreshed_at, not_after) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-00000000000a',
   now() - interval '3 days', now() - interval '1 hour', (now() - interval '5 minutes') at time zone 'UTC', null),
  ('00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-00000000000a',
   now() - interval '9 days', now() - interval '2 days', null, null),
  ('00000000-0000-4000-8000-0000000000a3', '00000000-0000-4000-8000-00000000000a',
   now() - interval '30 days', now() - interval '30 days', null, now() - interval '1 day'),
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-00000000000b',
   now(), now(), null, null);

-- A2 was named by its own device earlier.
insert into private.session_names (session_id, user_id, name) values
  ('00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-00000000000a', 'iPhone');

-- The table refuses a bad name even from a definer.
do $$
begin
  insert into private.session_names (session_id, user_id, name) values
    ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-00000000000b', E'a‮b');
  raise exception 'session_names took a name with a bidi override';
exception when check_violation then null;
end $$;

-- Person A, signed in on A1.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-00000000000a","session_id":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}',
  true);

do $$
declare
  ids uuid[];
  rows int;
begin
  -- A3 is past not_after and B1 is B's: neither is listed. Newest last use first.
  select array_agg(s.id order by ord) into ids
    from public.my_sessions() with ordinality as s(id, name, last_used, this_device, ord);
  if ids is distinct from array['00000000-0000-4000-8000-0000000000a1',
                                '00000000-0000-4000-8000-0000000000a2']::uuid[] then
    raise exception 'my_sessions listed %, expected A1 then A2', ids;
  end if;
  if not (select s.this_device from public.my_sessions() s where s.id = '00000000-0000-4000-8000-0000000000a1')
     or (select s.this_device from public.my_sessions() s where s.id = '00000000-0000-4000-8000-0000000000a2') then
    raise exception 'this_device is not A1 alone';
  end if;
  if (select s.name from public.my_sessions() s where s.id = '00000000-0000-4000-8000-0000000000a1') is not null then
    raise exception 'an unnamed session has a name';
  end if;
  if (select s.last_used from public.my_sessions() s where s.id = '00000000-0000-4000-8000-0000000000a1')
     not between extract(epoch from now() - interval '6 minutes')::bigint
             and extract(epoch from now() - interval '4 minutes')::bigint then
    raise exception 'last_used is not the UTC refresh 5 minutes ago';
  end if;

  perform public.name_my_session('iPhone Duo');
  if (select s.name from public.my_sessions() s where s.id = '00000000-0000-4000-8000-0000000000a1') <> 'iPhone Duo' then
    raise exception 'name_my_session did not name A1';
  end if;
  perform public.name_my_session('iPhone Simulator');
  select count(*) into rows from public.my_sessions();
  if rows <> 2 or (select s.name from public.my_sessions() s where s.id = '00000000-0000-4000-8000-0000000000a1') <> 'iPhone Simulator' then
    raise exception 'a second name_my_session did not rename A1 in place';
  end if;
end $$;

-- Bad names are refused with 22023.
do $$
declare
  bad text;
begin
  foreach bad in array array[repeat('a', 65), '', E'a\nb', E'a‮b'] loop
    begin
      perform public.name_my_session(bad);
      raise exception 'name_my_session took %', quote_literal(bad);
    exception when invalid_parameter_value then null;
    end;
  end loop;
  begin
    perform public.name_my_session(null);
    raise exception 'name_my_session took null';
  exception when invalid_parameter_value then null;
  end;
end $$;

-- Ending: another person's session, your own, then another of yours, twice.
do $$
begin
  perform public.end_my_session('00000000-0000-4000-8000-0000000000b1');
  perform public.end_my_session('00000000-0000-4000-8000-0000000000a1');
  perform public.end_my_session('00000000-0000-4000-8000-0000000000a2');
  perform public.end_my_session('00000000-0000-4000-8000-0000000000a2');
  perform public.end_my_session('00000000-0000-4000-8000-0000000000ff');
end $$;

reset role;
do $$
begin
  if not exists (select 1 from auth.sessions where id = '00000000-0000-4000-8000-0000000000b1') then
    raise exception 'end_my_session ended another person''s session';
  end if;
  if not exists (select 1 from auth.sessions where id = '00000000-0000-4000-8000-0000000000a1') then
    raise exception 'end_my_session ended the caller''s own session';
  end if;
  if exists (select 1 from auth.sessions where id = '00000000-0000-4000-8000-0000000000a2') then
    raise exception 'end_my_session left A2';
  end if;
  if exists (select 1 from private.session_names where session_id = '00000000-0000-4000-8000-0000000000a2') then
    raise exception 'A2''s name outlived its session';
  end if;
end $$;

insert into auth.sessions (id, user_id, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000a4', '00000000-0000-4000-8000-00000000000a', now(), now());

set local role authenticated;
select public.end_my_other_sessions();

reset role;
do $$
declare
  left_for_a uuid[];
begin
  select array_agg(id) into left_for_a from auth.sessions
   where user_id = '00000000-0000-4000-8000-00000000000a';
  if left_for_a is distinct from array['00000000-0000-4000-8000-0000000000a1']::uuid[] then
    raise exception 'end_my_other_sessions left A with %', left_for_a;
  end if;
  if not exists (select 1 from auth.sessions where id = '00000000-0000-4000-8000-0000000000b1') then
    raise exception 'end_my_other_sessions ended another person''s session';
  end if;
end $$;

-- Callers whose session is gone, expired, or someone else's are refused with 42501.
insert into auth.sessions (id, user_id, created_at, updated_at, not_after) values
  ('00000000-0000-4000-8000-0000000000a3', '00000000-0000-4000-8000-00000000000a',
   now() - interval '30 days', now() - interval '30 days', now() - interval '1 day');

set local role authenticated;
do $$
declare
  claims text;
  call text;
begin
  foreach claims in array array[
    '{"sub":"00000000-0000-4000-8000-00000000000a","session_id":"00000000-0000-4000-8000-0000000000ff","role":"authenticated"}',
    '{"sub":"00000000-0000-4000-8000-00000000000a","session_id":"00000000-0000-4000-8000-0000000000a3","role":"authenticated"}',
    '{"sub":"00000000-0000-4000-8000-00000000000b","session_id":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}',
    '{"sub":"00000000-0000-4000-8000-00000000000a","role":"authenticated"}'
  ] loop
    perform set_config('request.jwt.claims', claims, true);
    foreach call in array array[
      'select public.my_sessions()',
      $q$select public.name_my_session('iPhone')$q$,
      $q$select public.end_my_session('00000000-0000-4000-8000-0000000000b1')$q$,
      'select public.end_my_other_sessions()'
    ] loop
      begin
        execute call;
        raise exception '% ran for claims %', call, claims;
      exception when insufficient_privilege then null;
      end;
    end loop;
  end loop;
end $$;

-- Nobody signed in can call them at all.
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare
  call text;
begin
  foreach call in array array[
    'select public.my_sessions()',
    $q$select public.name_my_session('iPhone')$q$,
    $q$select public.end_my_session('00000000-0000-4000-8000-0000000000b1')$q$,
    'select public.end_my_other_sessions()'
  ] loop
    begin
      execute call;
      raise exception '% ran as anon', call;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

-- authenticated cannot reach the names table or the helpers directly.
reset role;
set local role authenticated;
do $$
declare
  call text;
begin
  foreach call in array array[
    'select count(*) from private.session_names',
    'select private.caller_session()'
  ] loop
    begin
      execute call;
      raise exception '% ran as authenticated', call;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

-- The grants themselves: the caller check above would refuse anon even without the revokes,
-- so a lost revoke shows only here.
reset role;
do $$
declare
  fn text;
begin
  foreach fn in array array[
    'public.my_sessions()',
    'public.name_my_session(text)',
    'public.end_my_session(uuid)',
    'public.end_my_other_sessions()'
  ] loop
    if has_function_privilege('anon', fn, 'execute') then
      raise exception 'anon can execute %', fn;
    end if;
    if not has_function_privilege('authenticated', fn, 'execute') then
      raise exception 'authenticated cannot execute %', fn;
    end if;
  end loop;
  foreach fn in array array['private.caller_session()', 'private.is_device_name(text)'] loop
    if has_function_privilege('anon', fn, 'execute') or has_function_privilege('authenticated', fn, 'execute') then
      raise exception '% is executable outside the definer functions', fn;
    end if;
  end loop;
  if has_schema_privilege('authenticated', 'private', 'usage') or has_schema_privilege('anon', 'private', 'usage') then
    raise exception 'the private schema is usable by a client role';
  end if;
end $$;

select 'ok' as result;

rollback;

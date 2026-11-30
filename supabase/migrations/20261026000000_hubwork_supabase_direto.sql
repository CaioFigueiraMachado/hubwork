-- HubWork sem servidor próprio: o app Flutter fala direto com o Supabase.
-- Login e cadastro ficam no Supabase Auth; as regras que estavam no servidor (route.ts)
-- ficam na função public.hub(), que roda no banco com as mesmas validações e mensagens.

-- 1) Senhas, sessões e tentativas de login agora são do Supabase Auth.
-- As tabelas antigas sessions/attempts ficam no banco, vazias e sem uso; a coluna password vira opcional.
alter table public.users alter column password drop not null;

-- 2) Utilitários
create or replace function public.hub_now() returns text language sql stable as $$
  select to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
$$;

create or replace function public.hub_iso(t timestamptz) returns text language sql stable as $$
  select to_char(t at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
$$;

create or replace function public.hub_check(ok boolean, message text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception using errcode = 'P0001', message = message; end if;
end $$;

-- Igual ao text() do servidor: texto obrigatório, sem espaços nas pontas e com limite.
create or replace function public.hub_text(v jsonb, max_len int default 200) returns text language plpgsql as $$
begin
  perform public.hub_check(jsonb_typeof(v) = 'string' and length(trim(v #>> '{}')) > 0 and length(v #>> '{}') <= max_len,
    'Confira os campos preenchidos.');
  return trim(v #>> '{}');
end $$;

create or replace function public.hub_notify(target text, msg text) returns void language sql security definer set search_path = public as $$
  insert into notices(id, user_id, message, created)
  select gen_random_uuid()::text, target, msg, hub_now()
  where exists (select 1 from users where id = target and notifications = 1)
$$;

-- 3) Perfil criado automaticamente quando alguém se cadastra no Auth
create or replace function public.hub_new_auth_user() returns trigger language plpgsql security definer set search_path = public as $$
declare r text := coalesce(new.raw_user_meta_data->>'role', 'client');
begin
  if r not in ('client', 'professional') then r := 'client'; end if;
  insert into users(id, name, email, role, created)
  values (new.id::text,
          left(coalesce(nullif(trim(new.raw_user_meta_data->>'name'), ''), split_part(new.email, '@', 1)), 80),
          lower(new.email), r, hub_now())
  on conflict (id) do nothing;
  perform hub_notify(new.id::text, 'Bem-vindo ao HubWork! Seu cadastro foi concluído.');
  return new;
end $$;
create trigger hub_on_auth_user_created after insert on auth.users
  for each row execute function public.hub_new_auth_user();

-- E-mail alterado e confirmado no Auth passa para o perfil
create or replace function public.hub_auth_email_changed() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update users set email = lower(new.email) where id = new.id::text;
  return new;
end $$;
create trigger hub_on_auth_email_changed after update of email on auth.users
  for each row when (old.email is distinct from new.email) execute function public.hub_auth_email_changed();

-- 4) Estado que a tela recebe (mesmo formato do antigo GET /api/hub)
create or replace function public.hub_state(uid text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u users; is_admin boolean;
begin
  select * into u from users where id = uid and active = 1;
  if u.id is null then return jsonb_build_object('user', null); end if;
  is_admin := u.role = 'admin';
  return jsonb_build_object(
    'user', to_jsonb(u) - 'password',
    'rooms', coalesce((select jsonb_agg(x order by x.name) from (
        select r.*, o.name as owner_name from rooms r join users o on o.id = r.owner_id where r.active = 1) x), '[]'),
    'bookings', coalesce((select jsonb_agg(x order by x.start desc) from (
        select b.*, r.name as room_name, r.image, r.capacity, r.owner_id, c.name as client_name
        from bookings b join rooms r on r.id = b.room_id join users c on c.id = b.user_id
        where is_admin or (u.role = 'professional' and r.owner_id = u.id) or (u.role = 'client' and b.user_id = u.id)) x), '[]'),
    'favorites', coalesce((select jsonb_agg(room_id) from favorites where user_id = u.id), '[]'),
    'notices', coalesce((select jsonb_agg(x order by x.created desc) from (
        select * from notices where user_id = u.id order by created desc limit 50) x), '[]'),
    'users', case when is_admin then coalesce((select jsonb_agg(x order by x.created desc) from (
        select id, name, email, role, phone, company, active, created from users) x), '[]') else '[]'::jsonb end,
    'tickets', coalesce((select jsonb_agg(x order by x.created desc) from (
        select t.*, tu.name as user_name from tickets t left join users tu on tu.id = t.user_id
        where is_admin or t.user_id = u.id) x), '[]')
  );
end $$;

-- 5) Todas as ações do site (antes em app/api/hub/route.ts)
create or replace function public.hub(body jsonb default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid text := auth.uid()::text;
  u users; a text := body->>'action';
  room rooms; v_old rooms; bk record;
  d_start timestamptz; d_end timestamptz; h numeric; id_new text;
  v_name text; v_location text; v_description text; v_capacity numeric; v_price numeric;
  images text[] := array['executiva.jpeg','consultorio.jpeg','estudio.jpeg','reuniao.jpeg','coworking.jpeg'];
  slots jsonb;
begin
  if a is null then return hub_state(uid); end if;
  select * into u from users where id = uid and active = 1;
  perform hub_check(u.id is not null, 'Entre na sua conta para continuar.');

  if a = 'availability' then
    select * into room from rooms where id = body->>'roomId' and active = 1;
    perform hub_check(room.id is not null, 'Sala não encontrada.');
    perform hub_check(coalesce(body->>'date', '') ~ '^\d{4}-\d{2}-\d{2}$', 'Data inválida.');
    begin d_start := ((body->>'date') || 'T03:00:00Z')::timestamptz;
    exception when others then perform hub_check(false, 'Data inválida.'); end;
    perform hub_check(to_char(d_start at time zone 'utc', 'YYYY-MM-DD') = body->>'date', 'Data inválida.');
    d_end := d_start + interval '1 day';
    select coalesce(jsonb_agg(jsonb_build_object('start', start, 'end', "end") order by start), '[]') into slots
      from bookings where room_id = room.id and status = 'confirmed' and start < hub_iso(d_end) and "end" > hub_iso(d_start);
    return jsonb_build_object('date', body->>'date', 'slots', slots, 'status', room.status);

  elsif a = 'profile' then
    v_name := hub_text(body->'name', 80);
    perform hub_check(u.role <> 'admin' or lower(trim(coalesce(body->>'email', ''))) = u.email, 'O e-mail da conta administrativa é fixo.');
    perform hub_check(not exists (select 1 from users where email = lower(trim(coalesce(body->>'email', ''))) and id <> u.id), 'Este e-mail já está em uso.');
    update users set name = v_name,
      phone = left(coalesce(body->>'phone', ''), 30),
      company = left(coalesce(body->>'company', ''), 100)
    where id = u.id;

  elsif a = 'settings' then
    update users set notifications = case when coalesce((body->>'notifications')::boolean, false) then 1 else 0 end where id = u.id;

  elsif a = 'read' then
    update notices set read = 1 where user_id = u.id;

  elsif a = 'favorite' then
    perform hub_check(exists (select 1 from rooms where id = body->>'roomId' and active = 1), 'Sala indisponível.');
    if coalesce((body->>'value')::boolean, false) then
      insert into favorites(user_id, room_id) values (u.id, body->>'roomId') on conflict do nothing;
    else
      delete from favorites where user_id = u.id and room_id = body->>'roomId';
    end if;

  elsif a in ('room', 'archiveRoom') then
    perform hub_check(u.role in ('admin', 'professional'), 'Acesso restrito.');
    if body->>'id' is not null then select * into v_old from rooms where id = body->>'id'; end if;
    perform hub_check(body->>'id' is null or v_old.id is not null, 'Sala não encontrada.');
    perform hub_check(v_old.id is null or u.role = 'admin' or v_old.owner_id = u.id, 'Você não pode editar esta sala.');
    if a = 'archiveRoom' then
      perform hub_check(v_old.id is not null, 'Sala não encontrada.');
      perform hub_check(not exists (select 1 from bookings where room_id = v_old.id and status = 'confirmed' and "end" > hub_now()),
        'Cancele as reservas futuras antes de arquivar a sala.');
      update rooms set active = 0 where id = v_old.id;
    else
      v_name := hub_text(body->'name', 80);
      v_location := hub_text(body->'location', 100);
      v_description := hub_text(body->'description', 1000);
      begin v_capacity := (body->>'capacity')::numeric; v_price := round((body->>'price')::numeric * 100);
      exception when others then v_capacity := null; v_price := null; end;
      perform hub_check(v_capacity is not null and v_capacity = trunc(v_capacity) and v_capacity between 1 and 500, 'Capacidade inválida.');
      perform hub_check(v_price is not null and v_price between 100 and 10000000, 'Valor inválido.');
      perform hub_check(body->>'status' in ('available', 'maintenance', 'inactive'), 'Status inválido.');
      perform hub_check(body->>'category' in ('Executiva', 'Consultório', 'Reunião', 'Estúdio'), 'Categoria inválida.');
      perform hub_check(body->>'image' = any(images), 'Selecione uma imagem.');
      if v_old.id is not null then
        update rooms set name = v_name, category = body->>'category', capacity = v_capacity, price = v_price,
          location = v_location, description = v_description, image = '/assets/' || (body->>'image'),
          amenities = '["Wi-fi","Ar-condicionado","TV","Café"]', status = body->>'status'
        where id = v_old.id;
      else
        insert into rooms(id, owner_id, name, category, capacity, price, location, description, image, amenities, status)
        values (gen_random_uuid()::text, u.id, v_name, body->>'category', v_capacity, v_price, v_location, v_description,
          '/assets/' || (body->>'image'), '["Wi-fi","Ar-condicionado","TV","Café"]', body->>'status');
      end if;
    end if;

  elsif a = 'book' then
    select * into room from rooms where id = body->>'roomId' and active = 1;
    perform hub_check(room.id is not null and room.status = 'available', 'Esta sala não está disponível para reservas.');
    begin d_start := (body->>'start')::timestamptz; d_end := (body->>'end')::timestamptz;
    exception when others then d_start := null; end;
    perform hub_check(d_start is not null and d_end is not null and d_start > now() and d_end > d_start, 'Confira a data e o horário da reserva.');
    h := extract(epoch from d_end - d_start) / 3600;
    perform hub_check(h >= 1 and h <= 12 and h = trunc(h), 'Reserve entre 1 e 12 horas completas.');
    perform hub_check((d_start at time zone 'utc' - interval '3 hours')::date = (d_end at time zone 'utc' - interval '3 hours')::date
      and extract(hour from d_start at time zone 'utc' - interval '3 hours') >= 8
      and extract(hour from d_end at time zone 'utc' - interval '3 hours') <= 20,
      'O funcionamento é das 08h às 20h, no horário de São Paulo.');
    perform hub_check(body->>'payment' in ('PIX', 'No local'), 'Selecione uma forma de pagamento.');
    -- Uma reserva por vez em cada sala, para o bloqueio de conflito valer mesmo com cliques simultâneos.
    perform pg_advisory_xact_lock(hashtext('hubwork-room:' || room.id));
    perform hub_check(not exists (select 1 from bookings where room_id = room.id and status = 'confirmed'
      and start < hub_iso(d_end) and "end" > hub_iso(d_start)), 'Esse horário já está reservado. Escolha outro.');
    id_new := 'HW-' || upper(left(replace(gen_random_uuid()::text, '-', ''), 8));
    insert into bookings(id, room_id, user_id, start, "end", total, status, payment, created)
    values (id_new, room.id, u.id, hub_iso(d_start), hub_iso(d_end), round(room.price * h), 'confirmed', body->>'payment', hub_now());
    perform hub_notify(u.id, format('Reserva %s confirmada: %s.', id_new, room.name));
    if room.owner_id <> u.id then perform hub_notify(room.owner_id, format('%s reservou %s (%s).', u.name, room.name, id_new)); end if;
    return hub_state(u.id) || jsonb_build_object('createdBooking', id_new);

  elsif a = 'cancel' then
    select b.*, r.owner_id into bk from bookings b join rooms r on r.id = b.room_id where b.id = body->>'id';
    perform hub_check(bk.id is not null and (bk.user_id = u.id or u.role = 'admin' or (u.role = 'professional' and bk.owner_id = u.id)),
      'Reserva não encontrada.');
    perform hub_check(bk.status = 'confirmed' and bk.start > hub_now(), 'Só é possível cancelar reservas futuras confirmadas.');
    update bookings set status = 'cancelled' where id = bk.id;
    perform hub_notify(bk.user_id, format('Reserva %s cancelada.', bk.id));

  elsif a = 'user' then
    perform hub_check(u.role = 'admin', 'Acesso restrito.');
    perform hub_check(body->>'id' <> u.id and not exists (select 1 from users where id = body->>'id' and role = 'admin'),
      'A conta do administrador principal não pode ser alterada aqui.');
    perform hub_check(body->>'role' in ('client', 'professional'), 'Perfil inválido.');
    update users set role = body->>'role', active = case when coalesce((body->>'active')::boolean, false) then 1 else 0 end
      where id = body->>'id';

  elsif a = 'ticket' then
    id_new := 'SUP-' || upper(left(replace(gen_random_uuid()::text, '-', ''), 8));
    insert into tickets(id, user_id, email, subject, message, created)
    values (id_new, u.id, u.email, hub_text(body->'subject', 100), hub_text(body->'message', 2000), hub_now());
    perform hub_notify(u.id, format('Chamado %s registrado. Acompanhe em Ajuda e suporte.', id_new));

  elsif a = 'resolveTicket' then
    perform hub_check(u.role = 'admin', 'Acesso restrito.');
    update tickets set status = 'closed' where id = body->>'id';

  else
    perform hub_check(false, 'Ação não reconhecida.');
  end if;
  return hub_state(u.id);
end $$;

-- 6) Pedido de recuperação de senha continua virando chamado para o administrador
create or replace function public.hub_recover(email text) returns void language sql security definer set search_path = public as $$
  insert into tickets(id, user_id, email, subject, message, created)
  select gen_random_uuid()::text, id, lower(hub_recover.email), 'Recuperação de acesso',
    'Solicitação de recuperação de senha. Contatar o usuário para verificar sua identidade.', hub_now()
  from users where users.email = lower(trim(hub_recover.email))
$$;

-- 7) Permissões: as tabelas continuam fechadas (RLS sem políticas); o app só usa as funções.
revoke all on function public.hub_state(text), public.hub_notify(text, text), public.hub_new_auth_user(),
  public.hub_auth_email_changed() from public, anon, authenticated;
grant execute on function public.hub(jsonb) to anon, authenticated;
grant execute on function public.hub_recover(text) to anon, authenticated;

alter function public.hub_text(jsonb, int) set search_path = public;
alter function public.hub_check(boolean, text) set search_path = public;
alter function public.hub_now() set search_path = public;
alter function public.hub_iso(timestamptz) set search_path = public;

-- 8) Conta do administrador (adm@gmail.com) e salas iniciais: criadas no projeto HubWork em 26/10/2026.
-- Para recriar em outro projeto, cadastre o admin em Authentication → Users e rode:
--   update public.users set role = 'admin', name = 'Administrador', company = 'HubWork Business Center' where email = 'adm@gmail.com';

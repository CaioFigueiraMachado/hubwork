-- Foto de perfil: arquivo no Supabase Storage (bucket público "avatars", pasta = id do usuário)
-- e o caminho do arquivo salvo em users.avatar.
alter table public.users add column if not exists avatar text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/png', 'image/jpeg', 'image/webp', 'image/gif'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Cada pessoa só envia e apaga arquivos dentro da própria pasta.
create policy "avatars: enviar a propria foto" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars: apagar a propria foto" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars: ver a propria pasta" on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- Salva (ou remove, com path nulo) a foto da conta logada e devolve o estado atualizado.
create or replace function public.hub_avatar(path text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare uid text := auth.uid()::text;
begin
  perform hub_check(uid is not null and exists (select 1 from users where id = uid and active = 1),
    'Entre na sua conta para continuar.');
  if path is not null then
    perform hub_check(length(path) <= 200 and path like uid || '/%'
      and exists (select 1 from storage.objects o where o.bucket_id = 'avatars' and o.name = path),
      'Não foi possível salvar a foto. Tente novamente.');
  end if;
  update users set avatar = path where id = uid;
  return hub(null);
end $$;
revoke all on function public.hub_avatar(text) from public, anon;
grant execute on function public.hub_avatar(text) to authenticated;

-- Estado da tela, agora com a foto na lista de usuários do administrador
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
        select id, name, email, role, phone, company, active, created, avatar from users) x), '[]') else '[]'::jsonb end,
    'tickets', coalesce((select jsonb_agg(x order by x.created desc) from (
        select t.*, tu.name as user_name from tickets t left join users tu on tu.id = t.user_id
        where is_admin or t.user_id = u.id) x), '[]')
  );
end $$;

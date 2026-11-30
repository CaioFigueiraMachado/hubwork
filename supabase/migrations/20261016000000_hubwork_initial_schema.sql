-- Tabelas do HubWork no Supabase (Postgres). Mesmos nomes e colunas do banco D1 original (db/schema.ts).
-- Já aplicada no projeto Supabase "HubWork". Guarde este arquivo para recriar o banco se precisar.
create table public.users (
  id text primary key,
  name text not null,
  email text not null unique,
  password text not null,
  role text not null,
  phone text not null default '',
  company text not null default '',
  active integer not null default 1,
  notifications integer not null default 1,
  created text not null
);
create table public.sessions (
  id text primary key,
  user_id text not null references public.users(id),
  expires bigint not null
);
create index sessions_user on public.sessions(user_id);
create table public.rooms (
  id text primary key,
  owner_id text not null references public.users(id),
  name text not null,
  category text not null,
  capacity integer not null,
  price integer not null,
  location text not null,
  description text not null,
  image text not null,
  amenities text not null,
  status text not null default 'available',
  active integer not null default 1,
  sensor text not null default 'offline',
  sensor_at text
);
create index rooms_owner on public.rooms(owner_id);
create table public.bookings (
  id text primary key,
  room_id text not null references public.rooms(id),
  user_id text not null references public.users(id),
  start text not null,
  "end" text not null,
  total integer not null,
  status text not null,
  payment text not null,
  created text not null
);
create index booking_room_time on public.bookings(room_id, start, "end");
create index booking_user on public.bookings(user_id);
create table public.favorites (
  user_id text not null references public.users(id),
  room_id text not null references public.rooms(id),
  primary key (user_id, room_id)
);
create index favorites_room on public.favorites(room_id);
create table public.notices (
  id text primary key,
  user_id text not null references public.users(id),
  message text not null,
  created text not null,
  read integer not null default 0
);
create index notice_user on public.notices(user_id);
create table public.tickets (
  id text primary key,
  user_id text references public.users(id),
  email text not null,
  subject text not null,
  message text not null,
  created text not null,
  status text not null default 'open'
);
create index tickets_user on public.tickets(user_id);
create table public.attempts (
  key text primary key,
  count integer not null,
  expires bigint not null
);
create table public.app_settings (
  key text primary key,
  value text not null
);
-- O servidor do HubWork acessa o banco direto (papel postgres), que ignora RLS.
-- Com RLS ligado e sem políticas, as chaves públicas da API não leem nada (senhas e sessões ficam protegidas).
alter table public.users enable row level security;
alter table public.sessions enable row level security;
alter table public.rooms enable row level security;
alter table public.bookings enable row level security;
alter table public.favorites enable row level security;
alter table public.notices enable row level security;
alter table public.tickets enable row level security;
alter table public.attempts enable row level security;
alter table public.app_settings enable row level security;

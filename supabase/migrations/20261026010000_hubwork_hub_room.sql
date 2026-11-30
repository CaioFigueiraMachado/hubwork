-- Hub Room (ESP32 no Wokwi via MQTT): o painel do administrador recebe as mensagens no navegador
-- e salva aqui o vínculo com a sala e a última leitura, como fazia o servidor antigo (hub-iot.ts).
-- A função hub() original passa a se chamar hub_core(); a nova hub() trata as ações do Hub Room
-- e acrescenta o estado "iot" para o administrador.

alter function public.hub(jsonb) rename to hub_core;
revoke all on function public.hub_core(jsonb) from public, anon, authenticated;

create or replace function public.hub_iot_state() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'topic', 'hubwork/bigodinho/7f47b037/sala01/estado',
    'broker', 'wss://broker.hivemq.com:8884/mqtt',
    'roomId', (select value::jsonb->>'roomId' from app_settings where key = 'hubroom:sala01:config'),
    'reading', (select value::jsonb from app_settings where key = 'hubroom:sala01:reading'))
$$;
revoke all on function public.hub_iot_state() from public, anon, authenticated;

create or replace function public.hub(body jsonb default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  a text := body->>'action';
  u users;
  cur jsonb; v_sensor text; payload text; received text; reading jsonb; result jsonb;
begin
  if a in ('iotConfig', 'iotReading') then
    select * into u from users where id = auth.uid()::text and active = 1;
    perform hub_check(u.id is not null, 'Entre na sua conta para continuar.');
    perform hub_check(u.role = 'admin', 'Acesso restrito ao administrador.');
    cur := hub_iot_state();

    if a = 'iotConfig' then
      perform hub_check(jsonb_typeof(body->'roomId') = 'string'
        and exists (select 1 from rooms where id = body->>'roomId' and active = 1), 'Selecione uma sala ativa.');
      if cur->>'roomId' is not null and cur->>'roomId' <> body->>'roomId' then
        update rooms set sensor = 'offline', sensor_at = null where id = cur->>'roomId';
      end if;
      insert into app_settings(key, value) values ('hubroom:sala01:config', jsonb_build_object('roomId', body->>'roomId')::text)
        on conflict (key) do update set value = excluded.value;
      if cur->'reading' is not null and jsonb_typeof(cur->'reading') = 'object' then
        update rooms set sensor = cur->'reading'->>'state', sensor_at = cur->'reading'->>'receivedAt' where id = body->>'roomId';
      end if;
      return hub_core(null) || jsonb_build_object('iot', hub_iot_state(), 'message', 'Sala 01 vinculada à sala selecionada.');
    end if;

    perform hub_check(body->>'topic' = 'hubwork/bigodinho/7f47b037/sala01/estado', 'Tópico de sensor inválido.');
    payload := trim(coalesce(body->>'payload', ''));
    v_sensor := case payload
      when 'Sala 01 | EM USO | Check-in confirmado' then 'occupied'
      when 'Sala 01 | MOVIMENTO DETECTADO | Sem check-in' then 'motion'
      when 'Sala 01 | SEM USO CONFIRMADO | Sem movimento' then 'unconfirmed' end;
    perform hub_check(v_sensor is not null and jsonb_typeof(body->'payload') = 'string' and length(body->>'payload') <= 200
      and jsonb_typeof(body->'retained') = 'boolean', 'Mensagem do sensor inválida.');
    -- Reler a mesma mensagem retida não pode inventar um horário mais novo.
    if (body->>'retained')::boolean and cur->'reading'->>'payload' = payload then
      return jsonb_build_object('iot', cur);
    end if;
    received := hub_now();
    reading := jsonb_build_object('state', v_sensor, 'payload', payload, 'receivedAt', received, 'retained', (body->>'retained')::boolean);
    insert into app_settings(key, value) values ('hubroom:sala01:reading', reading::text)
      on conflict (key) do update set value = excluded.value;
    if cur->>'roomId' is not null then
      update rooms set sensor = v_sensor, sensor_at = received where id = cur->>'roomId' and active = 1;
    end if;
    return jsonb_build_object('iot', cur || jsonb_build_object('reading', reading));
  end if;

  result := hub_core(body);
  if result ? 'user' and result->'user'->>'role' = 'admin' then
    result := result || jsonb_build_object('iot', hub_iot_state());
  end if;
  return result;
end $$;
grant execute on function public.hub(jsonb) to anon, authenticated;

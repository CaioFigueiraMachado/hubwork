-- Tela de pagamento: além de PIX e "No local", a reserva aceita cartão de crédito.
-- Só a bandeira, o final do cartão e as parcelas ficam registrados; o número completo e o CVV nunca saem do app.
do $$
declare def text := pg_get_functiondef('public.hub_core(jsonb)'::regprocedure);
begin
  def := replace(def,
    $a$perform hub_check(body->>'payment' in ('PIX', 'No local'), 'Selecione uma forma de pagamento.');$a$,
    $b$perform hub_check(body->>'payment' in ('PIX', 'No local')
      or body->>'payment' ~ '^Cartão (Visa|Mastercard|Elo|Amex|de crédito) final [0-9]{4}( em [2-6]x)?$',
      'Selecione uma forma de pagamento.');$b$);
  if position('Cartão (Visa' in def) = 0 then raise exception 'trecho de pagamento não encontrado em hub_core'; end if;
  execute def;
end $$;

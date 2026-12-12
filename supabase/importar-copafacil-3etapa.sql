-- Importa os resultados da 3ª Etapa (Copa Fácil, lidos em 12/12/2026 às 11h20) para o torneio de teste.
-- Usa o mesmo torneio do script teste-circuito-categorias.sql (o mais recente com categoria de dupla)
-- e os mesmos inscritos teste-cpr2-*. Rode aquele script antes, se ainda não rodou.
--   * Masculino: grupos A-D do Copa Fácil, fase de grupos completa (3 rodadas com placar)
--   * Feminino: grupo único de 6, 3 jogos com placar; o resto pendente
--   * Sub-21: só os grupos (nenhum jogo tinha placar). Só entra se o torneio tiver UMA categoria Sub-21
-- ATENÇÃO: APAGA todos os grupos/chaves que você tinha gerado no site para esse torneio (todas as categorias,
-- inclusive duplas) e coloca só os do Copa Fácil. Também marca "Próximos jogos a partir de" = agora (horário de Brasília),
-- para a aba Horários mostrar os jogos já feitos como concluídos e reprogramar os pendentes a partir de agora.
do $$
declare
  v_tid text; v_nome text; v_cats jsonb; k text; sl text;
  c_m text; c_f text; c_s text; n_sub int := 0;
begin
  select id, data->>'nome', data->'categorias' into v_tid, v_nome, v_cats
  from public.docs
  where col = 'torneios' and coalesce((data->>'apagado')::boolean, false) = false
    and exists (select 1 from jsonb_array_elements_text(data->'categorias') x where lower(x) like '%dupl%')
  order by coalesce((data->>'criadoEm')::bigint, 0) desc limit 1;
  if v_tid is null then raise exception 'Não achei nenhum torneio com categoria de dupla.'; end if;

  for k in select jsonb_array_elements_text(v_cats) loop
    sl := trim(both '-' from regexp_replace(translate(lower(k), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '[^a-z0-9]+', '-', 'g'));
    if sl like '%dupl%' then null;
    elsif sl like '%sub%21%' then n_sub := n_sub + 1; c_s := sl;
    elsif sl like '%masc%' then c_m := sl;
    elsif sl like '%fem%' then c_f := sl;
    end if;
  end loop;
  if c_m is null or c_f is null then raise exception 'Torneio "%" sem Masculino/Feminino: %', v_nome, v_cats; end if;

  delete from public.docs where path like 'chaves/' || v_tid || '.%';

  update public.docs set data = data || jsonb_build_object('retomar', jsonb_build_object(
      'hora', to_char(now() at time zone 'America/Sao_Paulo', 'HH24:MI'),
      'dia', case when data->'dia2'->>'data' = to_char(now() at time zone 'America/Sao_Paulo', 'YYYY-MM-DD') then 1 else 0 end))
  where path = 'torneios/' || v_tid;

  insert into public.docs (path, data) values
    ('chaves/' || v_tid || '.' || c_m, $j${"jog": {"teste-cpr2-20": {"nome": "Gabriel Cortez", "clube": ""}, "teste-cpr2-11": {"nome": "Joao Vitor Guttuzzo", "clube": "ASL"}, "teste-cpr2-16": {"nome": "Pedro Henrique Figueiredo", "clube": "ASL"}, "teste-cpr2-04": {"nome": "Carlos Eduardo Zammar Theodoro", "clube": "ASPG"}, "teste-cpr2-06": {"nome": "Frederico Tedeschi Kyosen", "clube": "ASL"}, "teste-cpr2-18": {"nome": "Vando Sebastiao de Araujo", "clube": "ASL"}, "teste-cpr2-10": {"nome": "Jerffson Caua Pimentel Borges", "clube": "ASL"}, "teste-cpr2-07": {"nome": "Gabriel Henrique Nishihara", "clube": "ASL"}, "teste-cpr2-17": {"nome": "Rodrigo Issamu Eto", "clube": "ASUMAR"}, "teste-cpr2-01": {"nome": "Ailton da Silva", "clube": "ASUMAR"}, "teste-cpr2-15": {"nome": "Nilton Cezar Virmond", "clube": "APADAG"}, "teste-cpr2-02": {"nome": "Andrey Miguel Neves da Cruz", "clube": "ASL"}, "teste-cpr2-09": {"nome": "Jacques Douglas Gasparotto Machado", "clube": "ASUMAR"}, "teste-cpr2-19": {"nome": "Wesley Franca de Oliveira", "clube": "AMS"}}, "grupos": [{"ids": ["teste-cpr2-20", "teste-cpr2-11", "teste-cpr2-16", "teste-cpr2-04"], "jogos": [["teste-cpr2-11", "teste-cpr2-04"], ["teste-cpr2-16", "teste-cpr2-20"], ["teste-cpr2-11", "teste-cpr2-16"], ["teste-cpr2-04", "teste-cpr2-20"], ["teste-cpr2-11", "teste-cpr2-20"], ["teste-cpr2-04", "teste-cpr2-16"]]}, {"ids": ["teste-cpr2-06", "teste-cpr2-18", "teste-cpr2-10", "teste-cpr2-07"], "jogos": [["teste-cpr2-18", "teste-cpr2-10"], ["teste-cpr2-07", "teste-cpr2-06"], ["teste-cpr2-18", "teste-cpr2-07"], ["teste-cpr2-10", "teste-cpr2-06"], ["teste-cpr2-18", "teste-cpr2-06"], ["teste-cpr2-10", "teste-cpr2-07"]]}, {"ids": ["teste-cpr2-17", "teste-cpr2-01", "teste-cpr2-15"], "jogos": [["teste-cpr2-15", "teste-cpr2-01"], ["teste-cpr2-15", "teste-cpr2-17"], ["teste-cpr2-01", "teste-cpr2-17"]]}, {"ids": ["teste-cpr2-02", "teste-cpr2-09", "teste-cpr2-19"], "jogos": [["teste-cpr2-09", "teste-cpr2-02"], ["teste-cpr2-09", "teste-cpr2-19"], ["teste-cpr2-02", "teste-cpr2-19"]]}], "res": {"g0-0": [3, 2, "7-11 11-8 8-11 12-10 11-9"], "g0-1": [1, 3, "9-11 4-11 11-7 8-11"], "g0-2": [3, 2, "6-11 11-9 9-11 13-11 11-4"], "g0-3": [1, 3, "11-7 5-11 5-11 6-11"], "g0-4": [2, 3, "11-7 7-11 4-11 11-9 7-11"], "g0-5": [3, 1, "11-9 11-9 9-11 11-7"], "g1-0": [3, 1, "11-5 7-11 11-8 11-8"], "g1-1": [0, 3, "9-11 8-11 9-11"], "g1-2": [3, 0, "11-8 14-12 11-7"], "g1-3": [0, 3, "5-11 4-11 7-11"], "g1-4": [0, 3, "2-11 4-11 8-11"], "g1-5": [2, 3, "10-12 6-11 11-9 11-7 9-11"], "g2-0": [0, 3, "2-11 3-11 2-11"], "g2-1": [0, 3, "1-11 3-11 1-11"], "g2-2": [0, 3, "6-11 4-11 6-11"], "g3-0": [0, 3, "7-11 9-11 9-11"], "g3-1": [3, 0, "11-2 11-2 11-3"], "g3-2": [3, 0, "11-3 11-6 11-4"]}, "mata": null, "origem": "copafacil"}$j$::jsonb || jsonb_build_object('cat', c_m, 'geradoEm', (extract(epoch from now())*1000)::bigint)),
    ('chaves/' || v_tid || '.' || c_f, $j${"jog": {"teste-cpr2-03": {"nome": "Anne Rafaely Neves da Cruz", "clube": "ASL"}, "teste-cpr2-05": {"nome": "Cristiane Mazza do Nascimento", "clube": "ASC"}, "teste-cpr2-14": {"nome": "Meiry Helen Andrade de Souza", "clube": "APADAG"}, "teste-cpr2-12": {"nome": "Josiane Maria Poleski", "clube": "ASC"}, "teste-cpr2-13": {"nome": "Julia Vitoria Martins dos Santos", "clube": "ASL"}, "teste-cpr2-08": {"nome": "Ivandra Rodrigues de Souza", "clube": "ASSBEL"}}, "grupos": [{"ids": ["teste-cpr2-03", "teste-cpr2-05", "teste-cpr2-14", "teste-cpr2-12", "teste-cpr2-13", "teste-cpr2-08"], "jogos": [["teste-cpr2-05", "teste-cpr2-13"], ["teste-cpr2-08", "teste-cpr2-03"], ["teste-cpr2-12", "teste-cpr2-14"], ["teste-cpr2-13", "teste-cpr2-12"], ["teste-cpr2-03", "teste-cpr2-05"], ["teste-cpr2-03", "teste-cpr2-14"], ["teste-cpr2-03", "teste-cpr2-12"], ["teste-cpr2-03", "teste-cpr2-13"], ["teste-cpr2-05", "teste-cpr2-14"], ["teste-cpr2-05", "teste-cpr2-12"], ["teste-cpr2-05", "teste-cpr2-08"], ["teste-cpr2-14", "teste-cpr2-13"], ["teste-cpr2-14", "teste-cpr2-08"], ["teste-cpr2-12", "teste-cpr2-08"], ["teste-cpr2-13", "teste-cpr2-08"]]}], "res": {"g0-0": [3, 2, "14-16 11-3 8-11 11-6 11-6"], "g0-1": [0, 3, "2-11 3-11 7-11"], "g0-3": [2, 3, "11-7 14-12 8-11 4-11 6-11"]}, "mata": null, "origem": "copafacil"}$j$::jsonb || jsonb_build_object('cat', c_f, 'geradoEm', (extract(epoch from now())*1000)::bigint))
  on conflict (path) do update set data = excluded.data;

  if n_sub = 1 then
    -- Gabriel Cortez joga o Sub-21 no Copa Fácil, mas não tinha idade na relação
    insert into public.docs (path, data) values ('inscricoes/teste-cpr2-20-sub21',
      jsonb_build_object('torneios', jsonb_build_object(v_tid, jsonb_build_object('nome','Gabriel Cortez','clube','','cat',c_s,'rating',0,'tempo',0,
        'criadoEm',(extract(epoch from now())*1000)::bigint,'porOrganizador',true))))
    on conflict (path) do nothing;
    insert into public.docs (path, data) values
      ('chaves/' || v_tid || '.' || c_s, $j${"jog": {"teste-cpr2-02-sub21": {"nome": "Andrey Miguel Neves da Cruz", "clube": "ASL"}, "teste-cpr2-07-sub21": {"nome": "Gabriel Henrique Nishihara", "clube": "ASL"}, "teste-cpr2-13-sub21": {"nome": "Julia Vitoria Martins dos Santos", "clube": "ASL"}, "teste-cpr2-16-sub21": {"nome": "Pedro Henrique Figueiredo", "clube": "ASL"}, "teste-cpr2-03-sub21": {"nome": "Anne Rafaely Neves da Cruz", "clube": "ASL"}, "teste-cpr2-06-sub21": {"nome": "Frederico Tedeschi Kyosen", "clube": "ASL"}, "teste-cpr2-20-sub21": {"nome": "Gabriel Cortez", "clube": ""}, "teste-cpr2-10-sub21": {"nome": "Jerffson Caua Pimentel Borges", "clube": "ASL"}}, "grupos": [{"ids": ["teste-cpr2-02-sub21", "teste-cpr2-07-sub21", "teste-cpr2-13-sub21", "teste-cpr2-16-sub21"], "jogos": [["teste-cpr2-13-sub21", "teste-cpr2-16-sub21"], ["teste-cpr2-07-sub21", "teste-cpr2-02-sub21"], ["teste-cpr2-02-sub21", "teste-cpr2-13-sub21"], ["teste-cpr2-07-sub21", "teste-cpr2-16-sub21"], ["teste-cpr2-02-sub21", "teste-cpr2-16-sub21"], ["teste-cpr2-07-sub21", "teste-cpr2-13-sub21"]]}, {"ids": ["teste-cpr2-03-sub21", "teste-cpr2-06-sub21", "teste-cpr2-20-sub21", "teste-cpr2-10-sub21"], "jogos": [["teste-cpr2-03-sub21", "teste-cpr2-20-sub21"], ["teste-cpr2-06-sub21", "teste-cpr2-10-sub21"], ["teste-cpr2-03-sub21", "teste-cpr2-06-sub21"], ["teste-cpr2-20-sub21", "teste-cpr2-10-sub21"], ["teste-cpr2-03-sub21", "teste-cpr2-10-sub21"], ["teste-cpr2-06-sub21", "teste-cpr2-20-sub21"]]}], "res": {}, "mata": null, "origem": "copafacil"}$j$::jsonb || jsonb_build_object('cat', c_s, 'geradoEm', (extract(epoch from now())*1000)::bigint))
    on conflict (path) do update set data = excluded.data;
  else
    raise notice 'Sub-21 não importado: o torneio tem % categorias Sub-21 (o Copa Fácil usa uma só, misto).', n_sub;
  end if;

  raise notice 'Importado no torneio "%" (%): masc=%, fem=%, sub21=%', v_nome, v_tid, c_m, c_f, coalesce(c_s,'-');
end $$;

-- ===== PARA DESFAZER (apaga os grupos/placares importados; os grupos antigos do site não voltam) =====
-- delete from public.docs where path like 'chaves/%' and data->>'origem' = 'copafacil';

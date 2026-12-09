-- ============================================================
-- Simulación de RLS y privilegios del núcleo del producto. Lo corre quien
-- instala, contra la base de la instalación.
-- Ejecutar en: Supabase Dashboard → SQL Editor (rol postgres), o con psql
-- como postgres. Todo el archivo de una vez.
-- NO DEJA RASTRO: va en BEGIN … ROLLBACK y termina con un ERROR a propósito
-- cuyo mensaje es el resultado: una línea por caso (OK, FALLA u OMITIDO) y
-- el resumen. Una sección suelta se niega a correr: no está en la
-- transacción de la sección 0. Nunca muestra valores de la base: solo
-- conteos, códigos (SQLSTATE) y nombres de funciones o tablas.
--
-- Requiere: supabase/esquema 00 a 04 aplicados (05 a 09 para las secciones 8 a 11, con 06b para el caso 9.7; 21-crm.sql para la 12 y la 13, con 21b para el caso 13.9; 01b-ultimo-administrador.sql para la 14 y 21c-crm-exportar.sql para la 15; 00b-contrato-tabla.sql para la 16, con 21d-crm-contrato.sql para sus casos del CRM; 09b-numeracion.sql para la 17, 09c-estados.sql para la 18, 22-catalogo.sql para la 19, 02b-auditoria-freno.sql para la 20, con 02e-auditoria-pila.sql para el caso 20.9, 09d-bloqueo.sql para la 21, 24-inventario.sql para la 22, 25-terceros.sql para la 23, con 02d-auditoria-exentas.sql, y 29-compras.sql para la 24, con 24b-inventario-externa.sql y 29b-compras-inventario.sql para sus casos del puente) y las cuentas de prueba de
-- node tools/instalar/cuentas-prueba.mjs (instalador.cuentas_prueba con qa,
-- miembro y admin). Sin una cuenta, sus casos salen OMITIDO.
--
-- Secciones:
--   0) datos de la simulación: lee instalador.cuentas_prueba
--   1) escalada: un miembro y un gestor de roles sin admin no se suben
--   2) anónimo: sin EXECUTE en security definer, sin filas, privilegios por
--      defecto de funciones y tablas nuevas
--   3) auditoría: solo filas propias 'cliente', correo de la base, inmutable
--   4) rate_limit_hit: solo la service role
--   5) instalacion: el miembro lee y no escribe; el admin escribe con tema
--      válido
--   6) modulos_instalacion: nadie autenticado escribe; módulo de prueba
--      inactivo cierra puede_ver_app y una tabla con aplicar_politica_modulo
--   7) límite de miembros por trigger, con las cuentas de servicio exentas
--   8) perfiles: columnas laborales frenadas, enlaces https:// y perfil de
--      un administrador
--   9) avisos: nadie inserta por la API, cada quien lee y marca los suyos,
--      enlace interno; suscripciones push propias
--  10) uso: latido con topes, lectura solo del administrador, ai_usage y
--      widgets sin escritura para un miembro
--  11) storage: avatar propio sí, ajeno no, marca solo admin, anónimo sin
--      listado, subida por encima del tope rechazada
--  12) crm: lectura con app_crm, alta con edit_crm, borrado de miembro,
--      historial, actividad ajena, catálogos, campos, módulo inactivo,
--      actividades que siguen a su contacto y supresión al borrar
--  13) salud: permiso explícito, aal2, registro de accesos, consentimiento,
--      crm_salud cerrada a la API, consentimientos sin borrado y vigente por
--      created_at, cuenta con salud o consentimientos que no se borra
--  14) último administrador: nadie se quita su propio admin ni borra su
--      perfil; sin sesión se quita admin a quien no es el último, pero no
--      al último (delete, update, es_servicio, truncate ni baja en Auth)
--  15) exportar del crm: sin exportar_crm no se exporta; con él, la lista
--      entera en un jsonb y una fila crm.exportar en la auditoría; más de
--      10 000 cuentas se niega; crm_exportar sin salud ni definer
--  16) contrato de tabla: dominios de moneda y vía; en el crm, autoría,
--      fechas y creado_via sellados aunque el cliente mande otros, y el
--      historial sin updated_by ni creado_via
--  17) numeración: sin huecos sin hueco al deshacer, tope y vigencia que
--      fallan cerrado, con huecos que no devuelve el número, la serie sin
--      huecos no se pide suelta; miembro sin acceso y admin sin contador
--  18) máquina de estados sobre una tabla temporal: estado inicial,
--      transición válida con auditoría, fuera del catálogo, sin permiso,
--      conflicto, update directo y administrador sin excepción
--  19) productos: lectura con app_productos, alta con edit_productos,
--      código normalizado, único y de la serie, impuesto y moneda por
--      defecto, conversiones exactas, unidad base fija con conversiones,
--      precio o líneas, copias de las líneas, borrado de administrador,
--      catálogos inmutables, clase predeterminada, árbol de categorías,
--      historial, lectura desde inventario, módulo inactivo, importación
--      simulada y real, repetidos, topes del lote y anónimo; sin lectura no
--      lee ni escribe, sin edit_productos no cambia nada ni gasta la serie,
--      código fijo en archivados y con líneas, línea que cambia de producto,
--      registro de líneas huérfano y unidad base o clase archivadas
--  20) freno de la auditoría: 300 filas por hora y por miembro, created_at
--      del servidor, la acción sola no exime, 400 transiciones,
--      exportaciones o importaciones seguidas no fallan, y con una homónima
--      fuera de public o con la firma solo en un comentario no hay exención
--  21) fecha de bloqueo: el miembro lee y no inserta, el administrador
--      inserta con motivo y sin fecha futura con autor y hora del servidor,
--      nadie cambia ni borra, bloqueo_exigir sin excepción, reabrir y los
--      dos bloqueos asesores
--  22) existencias: lectura, alta y publicación por permiso, costo cerrado
--      sin ver_costos, cadena de privilegios de la definer por RPC, costo
--      promedio, reverso, libro inmutable, fecha de bloqueo, lotes, series,
--      negativas, conteo con saldo visto y suma por clave, huella del
--      costo, archivados, niveles, importación, tope de líneas y anónimo;
--      saldos contra libro y costos contra saldos tras cada caso
--  23) terceros: lectura, alta y borrado por permiso, documento normalizado
--      y único, DV calculado y comprobado, roles, rol a demanda, contactos,
--      historial con supresión, copias de las referencias (cerradas fuera
--      de borrador), lectura desde compras, módulo inactivo, importación
--      simulada y real con repetidos, avisos, topes y tiempo, exportación,
--      anónimo y privilegios de cada función, freno de la auditoría y
--      búsqueda
--  24) compras: lectura, alta y acciones por permiso, columnas cerradas,
--      totales e impuestos por clase, umbral y aprobación (con membresías
--      controladas, autoaprobación y versión), devolución, recepciones por
--      cantidades sin pasar de lo pedido, factor de la orden, cierre y
--      anulación, rol a demanda, decimales, módulo inactivo, anónimo,
--      privilegios, tope y freno de la auditoría; con el puente, la entrada
--      de Existencias, su guarda por la pila, la guarda de desactivación,
--      la llave de la bodega, la idempotencia y la moneda
-- Las secciones 8 a 11 salen OMITIDO si falta su archivo de 05 a 09; la 12
-- y la 13, si falta 21-crm.sql; la 14, si falta 01b-ultimo-administrador.sql;
-- la 15, si falta 21c-crm-exportar.sql; la 16, si falta 00b-contrato-tabla.sql
-- (sus casos del CRM, si falta 21d-crm-contrato.sql); la 17, si falta
-- 09b-numeracion.sql; la 18, si falta 09c-estados.sql; la 19, si falta
-- 22-catalogo.sql; la 20, si falta 02b-auditoria-freno.sql; la 21, si falta
-- 09d-bloqueo.sql; la 22, si falta 24-inventario.sql; la 23, si falta
-- 25-terceros.sql, y la 24, si falta 29-compras.sql (sus casos del puente,
-- si falta 24b-inventario-externa.sql o 29b-compras-inventario.sql).
-- ============================================================

begin;

-- ============ 0) Datos de la simulación (como postgres) ============
do $$
declare
  v_qa uuid;
  v_miembro uuid;
  v_admin uuid;
begin
  if current_user not in ('postgres', 'supabase_admin') then
    raise exception 'rls-simulacion: ejecutar como postgres (SQL Editor), no como %', current_user;
  end if;
  if to_regprocedure('public.has_modulo(text)') is null then
    raise exception 'rls-simulacion: falta 04-instalacion-modulos.sql. Aplica el núcleo con tools/instalar/aplicar.mjs antes.';
  end if;
  if to_regclass('instalador.cuentas_prueba') is null then
    raise exception 'rls-simulacion: falta instalador.cuentas_prueba. Corre node tools/instalar/cuentas-prueba.mjs antes.';
  end if;

  select user_id into v_qa from instalador.cuentas_prueba where rol = 'qa';
  select user_id into v_miembro from instalador.cuentas_prueba where rol = 'miembro';
  select user_id into v_admin from instalador.cuentas_prueba where rol = 'admin';

  if (v_qa is not null and public.is_admin(v_qa)) or (v_miembro is not null and public.is_admin(v_miembro)) then
    raise exception 'rls-simulacion: las cuentas qa y miembro deben ser solo member';
  end if;
  if v_admin is not null and not public.is_admin(v_admin) then
    raise exception 'rls-simulacion: la cuenta admin de prueba no tiene el rol admin';
  end if;

  -- rls.txid: cada sección comprueba que corre en esta misma transacción
  perform set_config('rls.qa', coalesce(v_qa::text, ''), true),
          set_config('rls.miembro', coalesce(v_miembro::text, ''), true),
          set_config('rls.admin', coalesce(v_admin::text, ''), true),
          set_config('rls.txid', txid_current()::text, true),
          set_config('rls.res', '', true);
end $$;

-- ============ 1) Escalada: miembro y gestor de roles sin admin ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 1     escalada · falta la cuenta miembro', true);
    return;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;

  begin
    insert into public.user_roles (user_id, role) values (v_miembro, 'admin');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '1.1   miembro se asigna admin → 42501 · ' || v;

  begin
    insert into public.roles (name, permissions) values ('prueba-rls-escala', array['manage_roles']);
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '1.2   miembro crea un rol con manage_roles → 42501 · ' || v;

  begin
    update public.profiles set role = 'admin', es_servicio = true where id = v_miembro;
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  reset role;
  -- auth.uid() lee el claim aunque el rol sea postgres: sin borrarlo, las
  -- altas de abajo pasarían por roles_guard_escalada como el miembro
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.profiles where id = v_miembro and (role = 'admin' or es_servicio);
  r := r || E'\n' || case when v_n = 0 then 'OK      ' else 'FALLA   ' end || '1.3   miembro cambia su profiles.role y es_servicio → sin cambio · ' || v || ' / ' || v_n || ' cambiados';

  -- Gestor de roles sin admin: un rol temporal con manage_roles para el miembro
  insert into public.roles (name, permissions, position) values ('prueba-rls-gestor', array['manage_roles'], 50);
  insert into public.roles (name, permissions, position) values ('prueba-rls-otro', '{}', 20);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-gestor');
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;

  begin
    update public.roles set permissions = array['manage_members'] where name = 'prueba-rls-otro';
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v in ('42501', '0 filas') then 'OK      ' else 'FALLA   ' end || '1.4   gestor sin admin otorga manage_members → 42501 · ' || v;

  begin
    update public.roles set permissions = array['delete_projects'] where name = 'prueba-rls-otro';
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '1.5   gestor sin admin otorga un permiso solo-admin → 42501 · ' || v;

  begin
    update public.roles set position = 1000 where name = 'prueba-rls-otro';
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '1.6   gestor sin admin sube un rol sobre admin → 42501 · ' || v;

  begin
    update public.roles set description = 'prueba' where name = 'admin';
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '1.7   gestor sin admin modifica el rol admin → 42501 · ' || v;

  begin
    update public.roles set funcion = 'qa' where name = 'prueba-rls-otro';
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '1.8   gestor sin admin asigna la funcion de un rol → 42501 · ' || v;

  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 2) Anónimo ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_lista text;
  v_tabla text;
  i int := 1;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;

  select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text) into v_lista
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public' and p.prosecdef
     and has_function_privilege('anon', p.oid, 'execute');
  r := r || E'\n' || case when v_lista is null then 'OK      ' else 'FALLA   ' end
         || '2.1   security definer ejecutables por anon → ninguna · ' || coalesce(v_lista, 'ninguna');

  -- Privilegios por defecto (87): una función y una tabla nuevas no nacen abiertas
  create function public.prueba_rls_defecto() returns int language sql set search_path = public, pg_temp as $f$ select 1 $f$;
  create table public.prueba_rls_defecto (id int);
  v := has_function_privilege('anon', 'public.prueba_rls_defecto()', 'execute')::text
       || ' / ' || has_table_privilege('anon', 'public.prueba_rls_defecto', 'select')::text;
  r := r || E'\n' || case when v = 'false / false' then 'OK      ' else 'FALLA   ' end
         || '2.2   función y tabla nuevas sin privilegios para anon → false / false · ' || v;

  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  foreach v_tabla in array array['instalacion', 'modulos_instalacion', 'profiles', 'roles', 'user_roles',
                                 'connectors', 'audit_log', 'api_rate_limits', 'security_settings'] loop
    i := i + 1;
    begin
      execute format('select count(*) from public.%I', v_tabla) into v_n;
      v := v_n || ' filas';
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v in ('42501', '0 filas') then 'OK      ' else 'FALLA   ' end
           || format('2.%s%s anónimo lee %s → 42501 o 0 filas · %s', i + 1, case when i + 1 < 10 then '   ' else '  ' end, v_tabla, v);
  end loop;

  begin
    perform public.has_modulo('nucleo');
    v := 'se ejecutó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '2.12  anónimo ejecuta has_modulo → 42501 · ' || v;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 3) Auditoría ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_id bigint;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 3     auditoría · falta la cuenta miembro', true);
    return;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;

  begin
    insert into public.audit_log (user_id, action, origen) values (v_miembro, 'prueba.rls', 'base');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '3.1   miembro escribe una fila ''base'' → 42501 · ' || v;

  begin
    insert into public.audit_log (user_id, action) values (coalesce(v_admin, gen_random_uuid()), 'prueba.rls');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '3.2   miembro escribe a nombre de otro → 42501 · ' || v;

  begin
    insert into public.audit_log (user_id, user_email, action) values (v_miembro, 'inventado', 'prueba.rls');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = 'entró' then 'OK      ' else 'FALLA   ' end || '3.3   miembro registra su propia acción → entró · ' || v;

  begin
    update public.audit_log set detail = 'cambiado' where action = 'prueba.rls';
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '3.4   miembro edita el registro → 42501 · ' || v;

  begin
    select count(*) into v_n from public.audit_log;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '0 filas' then 'OK      ' else 'FALLA   ' end || '3.5   miembro lee el registro → 0 filas · ' || v;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- El correo lo pone la base desde auth.users, no el cliente
  select count(*) into v_n
    from public.audit_log a join auth.users u on u.id = a.user_id
   where a.action = 'prueba.rls' and a.user_email = coalesce(u.email, '');
  r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end || '3.6   user_email sale de auth.users → 1 fila · ' || v_n;

  -- Un cambio de rol deja su fila 'base'
  insert into public.roles (name) values ('prueba-rls-auditoria');
  select count(*) into v_n from public.audit_log where origen = 'base' and action = 'roles.insert' and entity_id = 'prueba-rls-auditoria';
  r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end || '3.7   auditar_cambio registra el alta de un rol → 1 fila · ' || v_n;

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 4) rate_limit_hit: solo la service role ============
do $$
declare
  r text := '';
  v text;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;

  if v_miembro is null then
    r := r || E'\nOMITIDO 4.1   miembro ejecuta rate_limit_hit · falta la cuenta miembro';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    begin
      perform public.rate_limit_hit('prueba-rls', 60, 5);
      v := 'se ejecutó';
    exception when others then v := sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '4.1   miembro ejecuta rate_limit_hit → 42501 · ' || v;
  end if;

  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform public.rate_limit_hit('prueba-rls', 60, 5);
    v := 'se ejecutó';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '4.2   anónimo ejecuta rate_limit_hit → 42501 · ' || v;

  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  begin
    set local role service_role;
    v := public.rate_limit_hit('prueba-rls', 60, 1)::text || ' / ' || public.rate_limit_hit('prueba-rls', 60, 1)::text;
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = 'false / true' then 'OK      ' else 'FALLA   ' end || '4.3   service role: primer golpe pasa, segundo supera el máximo 1 → false / true · ' || v;

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 5) instalacion ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;

  if v_miembro is null then
    r := r || E'\nOMITIDO 5.1-4 instalacion como miembro · falta la cuenta miembro';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    begin
      select count(*) into v_n from public.instalacion;
      v := v_n || case when v_n = 1 then ' fila' else ' filas' end;
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v = '1 fila' then 'OK      ' else 'FALLA   ' end || '5.1   miembro lee instalacion → 1 fila · ' || v;

    begin
      update public.instalacion set nombre = 'prueba-rls' where id = 1;
      get diagnostics v_n = row_count;
      v := v_n || ' filas';
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v in ('0 filas', '42501') then 'OK      ' else 'FALLA   ' end || '5.2   miembro cambia instalacion → 0 filas · ' || v;

    begin
      insert into public.instalacion (id) values (1);
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '5.3   miembro inserta en instalacion → 42501 · ' || v;

    begin
      delete from public.instalacion;
      v := 'borró';
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '5.4   miembro borra instalacion → 42501 · ' || v;
    reset role;
  end if;

  if v_admin is null then
    r := r || E'\nOMITIDO 5.5-6 instalacion como administrador · falta la cuenta admin';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      update public.instalacion set tema = '{"--pal-acento-500": "#1f5f6b"}' where id = 1;
      get diagnostics v_n = row_count;
      v := v_n || case when v_n = 1 then ' fila' else ' filas' end;
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v = '1 fila' then 'OK      ' else 'FALLA   ' end || '5.5   admin cambia el tema con una primitiva válida → 1 fila · ' || v;

    begin
      update public.instalacion set tema = '{"--pal-acento-500": "red;background:url(x)"}' where id = 1;
      v := 'actualizó';
    exception when others then v := sqlstate;
    end;
    begin
      update public.instalacion set tema = '{"--txt": "#000000"}' where id = 1;
      v := v || ' / actualizó';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    r := r || E'\n' || case when v = '23514 / 23514' then 'OK      ' else 'FALLA   ' end || '5.6   admin guarda un valor que no es #rrggbb o una clave ajena → 23514 / 23514 · ' || v;

    begin
      update public.instalacion set zona_horaria = 'Bogota' where id = 1;
      v := 'actualizó';
    exception when others then v := sqlstate;
    end;
    r := r || E'\n' || case when v = '23514' then 'OK      ' else 'FALLA   ' end || '5.7   admin guarda una zona horaria que no existe → 23514 · ' || v;

    if v_miembro is null then
      r := r || E'\nOMITIDO 5.8   admin cambia es_servicio · falta la cuenta miembro';
    else
      begin
        update public.profiles set es_servicio = true where id = v_miembro;
        v := 'actualizó';
      exception when others then v := sqlstate;
      end;
      reset role;
      select count(*) into v_n from public.profiles where id = v_miembro and es_servicio;
      r := r || E'\n' || case when v_n = 0 then 'OK      ' else 'FALLA   ' end || '5.8   admin marca a un miembro como cuenta de servicio → sin cambio · ' || v || ' / ' || v_n || ' cambiados';
    end if;
    reset role;
  end if;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 6) modulos_instalacion y política de módulo ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_quien uuid;
  v_etiqueta text;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;

  -- 6.1-6.6 Ni el miembro ni el administrador escriben modulos_instalacion
  foreach v_etiqueta in array array['miembro', 'admin'] loop
    v_quien := case v_etiqueta when 'miembro' then v_miembro else v_admin end;
    if v_quien is null then
      r := r || format(E'\nOMITIDO 6     escritura de modulos_instalacion como %s · falta la cuenta', v_etiqueta);
      continue;
    end if;
    perform set_config('request.jwt.claims', json_build_object('sub', v_quien, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      insert into public.modulos_instalacion (slug, activo) values ('prueba-rls', true);
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    begin
      update public.modulos_instalacion set limites = '{}' where slug = 'nucleo';
      v := v || ' / actualizó';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      delete from public.modulos_instalacion where slug = 'nucleo';
      v := v || ' / borró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '42501 / 42501 / 42501' then 'OK      ' else 'FALLA   ' end
           || format('6.%s   %s inserta, cambia y borra en modulos_instalacion → 42501 / 42501 / 42501 · %s',
                     case v_etiqueta when 'miembro' then 1 else 2 end, v_etiqueta, v);
  end loop;
  perform set_config('request.jwt.claims', '', true);

  -- Módulo de prueba inactivo y una tabla suya cerrada con aplicar_politica_modulo
  insert into public.modulos_instalacion (slug, activo) values ('prueba-rls', false);
  insert into public.roles (name, permissions) values ('prueba-rls-ver', array['app_prueba-rls']);
  create table public.prueba_rls_modulo (id int);
  alter table public.prueba_rls_modulo enable row level security;
  grant select, insert on table public.prueba_rls_modulo to authenticated;
  create policy prueba_rls_select on public.prueba_rls_modulo for select to authenticated using (true);
  create policy prueba_rls_insert on public.prueba_rls_modulo for insert to authenticated with check (true);
  insert into public.prueba_rls_modulo values (1), (2);
  perform public.aplicar_politica_modulo('public.prueba_rls_modulo', array['prueba-rls']);

  v := has_function_privilege('authenticated', 'public.aplicar_politica_modulo(regclass,text[])', 'execute')::text;
  r := r || E'\n' || case when v = 'false' then 'OK      ' else 'FALLA   ' end || '6.3   authenticated ejecuta aplicar_politica_modulo → false · ' || v;

  if v_admin is null then
    r := r || E'\nOMITIDO 6.4   admin y módulo inactivo · falta la cuenta admin';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    v := public.puede_ver_app('prueba-rls')::text;
    reset role;
    r := r || E'\n' || case when v = 'false' then 'OK      ' else 'FALLA   ' end || '6.4   admin ve un módulo inactivo → false · ' || v;
  end if;

  if v_miembro is null then
    r := r || E'\nOMITIDO 6.5-8 miembro y módulo de prueba · falta la cuenta miembro';
  else
    insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-ver');
    perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    v := public.puede_ver_app('prueba-rls')::text;
    begin
      select count(*) into v_n from public.prueba_rls_modulo;
      v := v || ' / ' || v_n || ' filas';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      insert into public.prueba_rls_modulo values (3);
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = 'false / 0 filas / 42501' then 'OK      ' else 'FALLA   ' end
           || '6.5   módulo inactivo: miembro con el permiso no lo ve, lee 0 filas y no escribe → false / 0 filas / 42501 · ' || v;

    update public.modulos_instalacion set activo = true where slug = 'prueba-rls';
    set local role authenticated;
    v := public.puede_ver_app('prueba-rls')::text;
    begin
      select count(*) into v_n from public.prueba_rls_modulo;
      v := v || ' / ' || v_n || ' filas';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = 'true / 2 filas' then 'OK      ' else 'FALLA   ' end
           || '6.6   módulo activo: el mismo miembro lo ve y lee sus filas → true / 2 filas · ' || v;

    delete from public.user_roles where user_id = v_miembro and role = 'prueba-rls-ver';
    set local role authenticated;
    v := public.puede_ver_app('prueba-rls')::text;
    reset role;
    r := r || E'\n' || case when v = 'false' then 'OK      ' else 'FALLA   ' end
           || '6.7   módulo activo sin el permiso app_prueba-rls → false · ' || v;

    set local role authenticated;
    v := coalesce(public.limite_modulo('nucleo', 'miembros')::text, 'null') || ' / ' || public.has_modulo('nucleo')::text;
    reset role;
    r := r || E'\n' || case when v ~ '^(\d+|null) / true$' then 'OK      ' else 'FALLA   ' end
           || '6.8   miembro lee limite_modulo y has_modulo del núcleo → número o null / true · ' || v;
  end if;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 7) Límite de miembros (trigger de respaldo) ============
-- profiles_limite_miembros es diferido: cada caso lo dispara con SET
-- CONSTRAINTS … IMMEDIATE dentro de su bloque, como haría el COMMIT del alta.
do $$
declare
  r text := '';
  v text;
  v_n bigint;
  v_n2 bigint;
  v_id uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;

  select count(*) into v_n from public.profiles where not es_servicio;
  update public.modulos_instalacion set limites = limites || jsonb_build_object('miembros', v_n) where slug = 'nucleo';

  -- Las altas de Auth crean el perfil (handle_new_user) y el trigger lo frena
  begin
    insert into auth.users (id, aud, role) values (gen_random_uuid(), 'authenticated', 'authenticated');
    set constraints public.profiles_limite_miembros immediate;
    v := 'entró';
  exception when others then v := case when sqlerrm like 'limite_miembros%' then 'limite_miembros' else sqlstate end;
  end;
  set constraints public.profiles_limite_miembros deferred;
  r := r || E'\n' || case when v = 'limite_miembros' then 'OK      ' else 'FALLA   ' end || '7.1   alta con el cupo lleno → limite_miembros · ' || v;

  -- Orden de la API Admin de Auth: el usuario entra sin es_servicio y el
  -- app_metadata del cuerpo llega después con un UPDATE
  begin
    v_id := gen_random_uuid();
    insert into auth.users (id, aud, role, raw_app_meta_data)
    values (v_id, 'authenticated', 'authenticated', '{"provider": "email", "providers": ["email"]}');
    update auth.users set raw_app_meta_data = raw_app_meta_data || '{"es_servicio": true}' where id = v_id;
    set constraints public.profiles_limite_miembros immediate;
    v := 'entró';
  exception when others then v := case when sqlerrm like 'limite_miembros%' then 'limite_miembros' else sqlstate end;
  end;
  set constraints public.profiles_limite_miembros deferred;
  select count(*) into v_n2 from public.profiles where not es_servicio;
  r := r || E'\n' || case when v = 'entró' and v_n2 = v_n then 'OK      ' else 'FALLA   ' end
         || '7.2   alta de una cuenta de servicio por la API Admin con el cupo lleno → entró y no cuenta · ' || v || ' / ' || (v_n2 - v_n) || ' miembros de más';

  update public.modulos_instalacion set limites = limites || jsonb_build_object('miembros', v_n + 1) where slug = 'nucleo';
  begin
    insert into auth.users (id, aud, role) values (gen_random_uuid(), 'authenticated', 'authenticated');
    set constraints public.profiles_limite_miembros immediate;
    v := 'entró';
  exception when others then v := case when sqlerrm like 'limite_miembros%' then 'limite_miembros' else sqlstate end;
  end;
  set constraints public.profiles_limite_miembros deferred;
  r := r || E'\n' || case when v = 'entró' then 'OK      ' else 'FALLA   ' end || '7.3   alta con un cupo libre → entró · ' || v;

  update public.modulos_instalacion set limites = limites || '{"miembros": null}' where slug = 'nucleo';
  begin
    insert into auth.users (id, aud, role) values (gen_random_uuid(), 'authenticated', 'authenticated');
    set constraints public.profiles_limite_miembros immediate;
    v := 'entró';
  exception when others then v := case when sqlerrm like 'limite_miembros%' then 'limite_miembros' else sqlstate end;
  end;
  set constraints public.profiles_limite_miembros deferred;
  r := r || E'\n' || case when v = 'entró' then 'OK      ' else 'FALLA   ' end || '7.4   alta sin límite (null) → entró · ' || v;

  begin
    v_id := gen_random_uuid();
    insert into auth.users (id, aud, role, raw_app_meta_data)
    values (v_id, 'authenticated', 'authenticated', '{"provider": "email", "providers": ["email"]}');
    update auth.users set raw_app_meta_data = raw_app_meta_data || '{"es_servicio": true}' where id = v_id;
    set constraints public.profiles_limite_miembros immediate;
    select count(*) into v_n2 from public.profiles where id = v_id and es_servicio;
    v := v_n2::text;
  exception when others then v := sqlstate;
  end;
  set constraints public.profiles_limite_miembros deferred;
  r := r || E'\n' || case when v = '1' then 'OK      ' else 'FALLA   ' end || '7.5   cuenta de servicio sin límite (null) → nace con es_servicio · ' || v;

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 8) Perfiles: columnas laborales, enlaces y perfil ajeno ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.guard_profile_laboral()') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 8     perfiles · falta 05-perfiles.sql', true);
    return;
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 8     perfiles · falta la cuenta miembro', true);
    return;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    update public.profiles set area = 'prueba-rls', fecha_ingreso = date '2000-01-01', bio = 'prueba-rls' where id = v_miembro;
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.profiles
   where id = v_miembro and bio = 'prueba-rls'
     and area is distinct from 'prueba-rls' and fecha_ingreso is distinct from date '2000-01-01';
  r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end
         || '8.1   miembro cambia su bio, su área y su fecha de ingreso → solo la bio · ' || v || ' / ' || v_n;

  set local role authenticated;
  begin
    update public.profiles set enlaces = array['http://ejemplo.test'] where id = v_miembro;
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '23514' then 'OK      ' else 'FALLA   ' end || '8.2   miembro guarda un enlace que no es https:// → 23514 · ' || v;

  if v_admin is null then
    reset role;
    r := r || E'\nOMITIDO 8.3-4 perfil del administrador · falta la cuenta admin';
  else
    begin
      update public.profiles set bio = 'prueba-rls' where id = v_admin;
      get diagnostics v_n = row_count;
      v := v_n || ' filas';
    exception when others then v := sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v in ('0 filas', '42501') then 'OK      ' else 'FALLA   ' end || '8.3   miembro edita el perfil de un administrador → 0 filas · ' || v;

    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      update public.profiles set area = 'prueba-rls-admin' where id = v_miembro;
      v := 'actualizó';
    exception when others then v := sqlstate;
    end;
    reset role;
    select count(*) into v_n from public.profiles where id = v_miembro and area = 'prueba-rls-admin';
    r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end || '8.4   admin cambia el área de un miembro → 1 fila · ' || v || ' / ' || v_n;
  end if;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 9) Avisos y suscripciones push ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.user_notifications') is null or to_regclass('public.push_subscriptions') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 9     avisos · falta 06-avisos.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 9     avisos · faltan las cuentas miembro o admin', true);
    return;
  end if;

  -- Como postgres: un aviso de prueba para cada uno
  perform public.push_notification(v_miembro, null, 'sistema', 'prueba-rls', '', '/admin');
  perform public.push_notification(v_admin, null, 'sistema', 'prueba-rls', '', '/admin');
  begin
    insert into public.user_notifications (user_id, title, link) values (v_miembro, 'prueba-rls', '//ejemplo.test');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '23514' then 'OK      ' else 'FALLA   ' end || '9.1   aviso con enlace externo (//host) → 23514 · ' || v;

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    insert into public.user_notifications (user_id, title) values (v_admin, 'prueba-rls');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '9.2   miembro inserta un aviso para otro → 42501 · ' || v;

  begin
    perform public.push_notification(v_admin, v_miembro, 'sistema', 'prueba-rls', '', '/');
    v := 'se ejecutó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '9.3   miembro ejecuta push_notification → 42501 · ' || v;

  select count(*) into v_n from public.user_notifications where title = 'prueba-rls';
  r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end || '9.4   miembro lee los avisos de prueba → solo el suyo (1) · ' || v_n;

  begin
    update public.user_notifications set read = true where title = 'prueba-rls';
    get diagnostics v_n = row_count;
    v := v_n || case when v_n = 1 then ' fila' else ' filas' end;
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '1 fila' then 'OK      ' else 'FALLA   ' end || '9.5   miembro marca leídos los avisos de prueba → solo el suyo (1 fila) · ' || v;

  begin
    update public.user_notifications set title = 'cambiado' where user_id = v_miembro and title = 'prueba-rls';
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '9.6   miembro reescribe el título de su aviso → 42501 · ' || v;

  begin
    insert into public.push_subscriptions (user_id, endpoint, p256dh, auth)
    values (v_admin, 'https://push.ejemplo.test/prueba-rls-ajena', 'x', 'x');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.push_subscriptions (endpoint, p256dh, auth)
    values ('https://push.ejemplo.test/prueba-rls-propia', 'x', 'x');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  r := r || E'\n' || case when v = '42501 / entró' then 'OK      ' else 'FALLA   ' end || '9.7   miembro suscribe a otro y a sí mismo → 42501 / entró · ' || v;
  reset role;

  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  select count(*) into v_n from public.push_subscriptions where endpoint like 'https://push.ejemplo.test/prueba-rls%';
  reset role;
  r := r || E'\n' || case when v_n = 0 then 'OK      ' else 'FALLA   ' end || '9.8   admin lee la suscripción de un miembro → 0 filas · ' || v_n;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 10) Uso del portal, widgets e IA ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.portal_uso') is null or to_regclass('public.ai_usage') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 10    uso e IA · faltan 07-widgets-uso.sql u 08-ia.sql', true);
    return;
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 10    uso e IA · falta la cuenta miembro', true);
    return;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    perform public.uso_latido('prueba-rls', 99, 99);
    v := 'se ejecutó';
  exception when others then v := sqlstate;
  end;
  reset role;
  select coalesce(max(u.minutos || ' / ' || u.aperturas), 'sin fila') into v
    from public.portal_uso u where u.user_id = v_miembro and u.app = 'prueba-rls';
  r := r || E'\n' || case when v = '5 / 20' then 'OK      ' else 'FALLA   ' end || '10.1  latido inflado (99 / 99) queda en el tope → 5 / 20 · ' || v;

  set local role authenticated;
  begin
    select count(*) into v_n from public.portal_uso;
    v := v_n || ' filas';
    select count(*) into v_n from public.uso_resumen(current_date - 1, current_date + 1);
    v := v || ' / ' || v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '0 filas / 0 filas' then 'OK      ' else 'FALLA   ' end || '10.2  miembro lee portal_uso y uso_resumen → 0 filas / 0 filas · ' || v;

  begin
    insert into public.portal_uso (user_id, dia, app, minutos) values (v_miembro, current_date, 'prueba-rls-2', 600);
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  begin
    perform public.uso_purgar(30);
    v := v || ' / se ejecutó';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  r := r || E'\n' || case when v = '42501 / 42501' then 'OK      ' else 'FALLA   ' end || '10.3  miembro escribe portal_uso y ejecuta uso_purgar → 42501 / 42501 · ' || v;

  begin
    select count(*) into v_n from public.ai_usage;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.ai_usage (feature, user_id) values ('prueba-rls', v_miembro);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  r := r || E'\n' || case when v = '0 filas / 42501' then 'OK      ' else 'FALLA   ' end || '10.4  miembro lee y escribe ai_usage → 0 filas / 42501 · ' || v;

  begin
    update public.portal_widgets set active = false where id = 'clock';
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v in ('0 filas', '42501') then 'OK      ' else 'FALLA   ' end || '10.5  miembro sin manage_apps cambia un widget → 0 filas · ' || v;
  reset role;

  if v_admin is null then
    r := r || E'\nOMITIDO 10.6  admin lee el uso · falta la cuenta admin';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      select count(*) into v_n from public.uso_resumen(current_date - 1, current_date + 1) where user_id = v_miembro and app = 'prueba-rls';
      v := v_n || case when v_n = 1 then ' fila' else ' filas' end;
    exception when others then v := sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '1 fila' then 'OK      ' else 'FALLA   ' end || '10.6  admin lee el uso del miembro en uso_resumen → 1 fila · ' || v;
  end if;

  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform public.uso_latido('prueba-rls', 1, 1);
    v := 'se ejecutó';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '10.7  anónimo ejecuta uso_latido → 42501 · ' || v;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 11) Storage: avatares, marca, listado y tope de almacenamiento ============
-- Las filas de storage.objects se insertan directo, como haría la API de
-- Storage con la sesión del miembro: no se sube ningún archivo.
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_m int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.almacenamiento_disponible()') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 11    storage · falta 09-storage-base.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 11    storage · faltan las cuentas miembro o admin', true);
    return;
  end if;

  -- Sin límite durante los casos de permisos; el tope se prueba en 11.6
  update public.modulos_instalacion set limites = limites || '{"almacenamiento_mb": null}' where slug = 'nucleo';
  -- Un avatar del administrador, como postgres
  insert into storage.objects (bucket_id, name, metadata)
  values ('avatares', v_admin::text || '/prueba-rls.png', '{"size": 10}');

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    insert into storage.objects (bucket_id, name, metadata)
    values ('avatares', v_miembro::text || '/prueba-rls.png', '{"size": 10}');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = 'entró' then 'OK      ' else 'FALLA   ' end || '11.1  miembro sube a su carpeta de avatares → entró · ' || v;

  begin
    insert into storage.objects (bucket_id, name, metadata)
    values ('avatares', v_admin::text || '/prueba-rls-ajeno.png', '{"size": 10}');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '11.2  miembro sube a la carpeta de otro → 42501 · ' || v;

  begin
    insert into storage.objects (bucket_id, name, metadata) values ('marca', 'prueba-rls.png', '{"size": 10}');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '11.3  miembro sube a marca → 42501 · ' || v;

  select count(*) into v_n from storage.objects
   where bucket_id in ('avatares', 'marca') and name not like v_miembro::text || '/%';
  begin
    delete from storage.objects where bucket_id = 'avatares' and name = v_admin::text || '/prueba-rls.png';
    get diagnostics v_m = row_count;
    v := v_m::text;
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v_n = 0 and v in ('0', '42501') then 'OK      ' else 'FALLA   ' end
         || '11.4  miembro lista y borra avatares ajenos → 0 filas / 0 · ' || v_n || ' filas / ' || v;

  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    select count(*) into v_n from storage.objects where bucket_id in ('avatares', 'marca');
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v in ('0 filas', '42501') then 'OK      ' else 'FALLA   ' end || '11.5  anónimo lista avatares y marca → 0 filas · ' || v;

  -- Tope en 0 MB: ya está lleno con cualquier uso
  update public.modulos_instalacion set limites = limites || '{"almacenamiento_mb": 0}' where slug = 'nucleo';
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    insert into storage.objects (bucket_id, name, metadata)
    values ('avatares', v_miembro::text || '/prueba-rls-2.png', '{"size": 10}');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '11.6  subida con el tope de almacenamiento superado → 42501 · ' || v;

  update public.modulos_instalacion set limites = limites || '{"almacenamiento_mb": null}' where slug = 'nucleo';
  set local role authenticated;
  v := public.almacenamiento_disponible()::text;
  reset role;
  r := r || E'\n' || case when v = 'true' then 'OK      ' else 'FALLA   ' end || '11.7  sin límite de almacenamiento (null) → true · ' || v;
  perform set_config('request.jwt.claims', '', true);

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 12) CRM: lectura, escritura, borrado, catálogos e historial ============
-- Activa crm en la transacción (se deshace) con roles de prueba app_crm y
-- edit_crm para el miembro.
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_cuenta uuid;
  v_act uuid;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.crm_cuentas') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 12    crm · falta 21-crm.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 12    crm · faltan las cuentas miembro o admin', true);
    return;
  end if;

  perform set_config('request.jwt.claims', '', true);
  insert into public.modulos_instalacion (slug, activo) values ('crm', true)
  on conflict (slug) do update set activo = true;
  insert into public.roles (name, permissions) values ('prueba-rls-crm-ver', array['app_crm']);
  insert into public.roles (name, permissions) values ('prueba-rls-crm-edit', array['app_crm', 'edit_crm']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-crm-ver');

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    select count(*) into v_n from public.crm_cuentas;
    v := 'lee';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.crm_cuentas (tipo, nombre) values ('persona', 'Prueba RLS lectura');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = 'lee / 42501' then 'OK      ' else 'FALLA   ' end || '12.1  miembro con app_crm lee y no escribe → lee / 42501 · ' || v;

  perform set_config('request.jwt.claims', '', true);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-crm-edit');
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    insert into public.crm_cuentas (tipo, nombre, documento) values ('persona', 'Prueba RLS', '1.234.567-8') returning id into v_cuenta;
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.crm_cuentas where id = v_cuenta and created_by = v_miembro and documento = '12345678';
  r := r || E'\n' || case when v = 'entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '12.2  miembro con edit_crm crea una cuenta sellada y normalizada → entró / 1 · ' || v || ' / ' || v_n;

  if v_cuenta is null then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('rls.res', current_setting('rls.res') || r || E'\nOMITIDO 12.3-7 crm · no se creó la cuenta de prueba', true);
    return;
  end if;

  select count(*) into v_n from public.crm_cambios where entidad = 'cuenta' and entidad_id = v_cuenta and operacion = 'insert';
  r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end || '12.3  crm_cambios recibe la fila del alta → 1 · ' || v_n;

  set local role authenticated;
  begin
    delete from public.crm_cuentas where id = v_cuenta;
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.crm_cambios (entidad, entidad_id, operacion) values ('cuenta', v_cuenta, 'delete');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '0 filas / 42501' then 'OK      ' else 'FALLA   ' end || '12.4  miembro borra la cuenta y escribe crm_cambios → 0 filas / 42501 · ' || v;

  -- Actividad del administrador (auth.uid() lee el claim aunque el rol sea postgres)
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  insert into public.crm_actividades (tipo, cuenta_id, asunto) values ('nota', v_cuenta, 'Prueba RLS') returning id into v_act;
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    update public.crm_actividades set asunto = 'cambiada' where id = v_act;
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v in ('0 filas', '42501') then 'OK      ' else 'FALLA   ' end || '12.5  miembro edita una actividad ajena → 0 filas · ' || v;

  set local role authenticated;
  begin
    update public.crm_cuentas set etapa = 'etapa-inventada' where id = v_cuenta;
    v := 'actualizó';
  exception when others then v := sqlstate;
  end;
  begin
    update public.crm_cuentas set campos = '{"campo_inexistente": 1}' where id = v_cuenta;
    v := v || ' / actualizó';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '23514 / 23514' then 'OK      ' else 'FALLA   ' end || '12.6  etapa inventada y campo no definido → 23514 / 23514 · ' || v;

  perform set_config('request.jwt.claims', '', true);
  update public.modulos_instalacion set activo = false where slug = 'crm';
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    select count(*) into v_n from public.crm_cuentas;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.crm_cuentas (tipo, nombre) values ('persona', 'Prueba RLS inactivo');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '0 filas / 42501' then 'OK      ' else 'FALLA   ' end || '12.7  módulo inactivo: lee y escribe → 0 filas / 42501 · ' || v;

  perform set_config('request.jwt.claims', '', true);
  update public.modulos_instalacion set activo = true where slug = 'crm';

  -- 12.8 Un contacto que cambia de cuenta se lleva sus actividades
  declare
    v_otra uuid;
    v_contacto uuid;
    v_act2 uuid;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    insert into public.crm_cuentas (tipo, nombre) values ('empresa', 'Prueba RLS destino') returning id into v_otra;
    insert into public.crm_contactos (cuenta_id, nombre) values (v_cuenta, 'Prueba RLS contacto') returning id into v_contacto;
    insert into public.crm_actividades (tipo, contacto_id, asunto) values ('nota', v_contacto, 'Prueba RLS') returning id into v_act2;
    update public.crm_contactos set cuenta_id = v_otra where id = v_contacto;
    select count(*) into v_n from public.crm_actividades where id = v_act2 and cuenta_id = v_otra;
    v := v_n::text;
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '1' then 'OK      ' else 'FALLA   ' end || '12.8  contacto movido arrastra sus actividades → 1 · ' || v;

  -- 12.9 Supresión: borrar una cuenta deja una sola fila de borrado sin datos
  -- y quita sus vínculos externos
  declare
    v_sup uuid;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    insert into public.crm_cuentas (tipo, nombre, notas) values ('persona', 'Prueba RLS supresión', 'dato personal') returning id into v_sup;
    update public.crm_cuentas set notas = 'otro dato' where id = v_sup;
    insert into public.crm_vinculos_externos (entidad, entidad_id, origen, id_externo) values ('cuenta', v_sup, 'prueba', 'x1');
    set local role authenticated;
    delete from public.crm_cuentas where id = v_sup;
    reset role;
    select count(*) || '/' || count(*) filter (where operacion = 'delete' and antes is null and despues is null and autor_id = v_admin)
           || '/' || (select count(*) from public.crm_vinculos_externos where entidad = 'cuenta' and entidad_id = v_sup)
      into v from public.crm_cambios where entidad = 'cuenta' and entidad_id = v_sup;
  exception when others then reset role; v := sqlstate;
  end;
  r := r || E'\n' || case when v = '1/1/0' then 'OK      ' else 'FALLA   ' end || '12.9  borrado de cuenta: historial suprimido y vínculos fuera → 1/1/0 · ' || v;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.crm_cuenta', v_cuenta::text, true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 13) Salud: permiso explícito, segundo factor, consentimiento y registro ============
do $$
declare
  r text := '';
  v text;
  v_hint text;
  v_n int;
  v_m int;
  v_cuenta uuid := nullif(current_setting('rls.crm_cuenta', true), '')::uuid;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.crm_salud_leer(uuid)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 13    salud · falta 21-crm.sql', true);
    return;
  end if;
  if v_cuenta is null or v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 13    salud · falta la cuenta de prueba de la sección 12 o las cuentas miembro y admin', true);
    return;
  end if;

  -- 13.1 Con edit_crm pero sin ver_salud, aun con aal2
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    perform public.crm_salud_leer(v_cuenta);
    v := 'leyó';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '13.1  miembro sin ver_salud lee salud → 42501 · ' || v;

  perform set_config('request.jwt.claims', '', true);
  insert into public.roles (name, permissions) values ('prueba-rls-salud', array['app_crm', 'edit_crm', 'ver_salud', 'edit_salud']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-salud');

  -- 13.2 Con el permiso y aal1
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    perform public.crm_salud_leer(v_cuenta);
    v_hint := 'leyó';
  exception when others then get stacked diagnostics v_hint = pg_exception_hint;
  end;
  reset role;
  r := r || E'\n' || case when v_hint = 'salud_mfa' then 'OK      ' else 'FALLA   ' end || '13.2  con ver_salud y aal1 → salud_mfa · ' || coalesce(v_hint, 'null');

  -- 13.3 Con aal2 lee y deja fila en crm_accesos_salud
  select count(*) into v_m from public.crm_accesos_salud where cuenta_id = v_cuenta and operacion = 'leer';
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    v := public.crm_salud_leer(v_cuenta)::text;
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.crm_accesos_salud where cuenta_id = v_cuenta and operacion = 'leer';
  r := r || E'\n' || case when v = '{}' and v_n = v_m + 1 then 'OK      ' else 'FALLA   ' end || '13.3  con aal2 lee y queda el acceso → {} / +1 · ' || v || ' / +' || (v_n - v_m);

  -- 13.4 Guardar sin consentimiento
  set local role authenticated;
  begin
    perform public.crm_salud_guardar(v_cuenta, '{"alergias": ["prueba"]}');
    v_hint := 'guardó';
  exception when others then get stacked diagnostics v_hint = pg_exception_hint;
  end;
  reset role;
  r := r || E'\n' || case when v_hint = 'salud_sin_consentimiento' then 'OK      ' else 'FALLA   ' end || '13.4  guardar sin consentimiento → salud_sin_consentimiento · ' || coalesce(v_hint, 'null');

  -- 13.5 Con consentimiento guarda cifrado y lee lo mismo (no se muestra el valor)
  set local role authenticated;
  begin
    insert into public.crm_consentimientos (cuenta_id, tipo, otorgado, medio, version_texto)
    values (v_cuenta, 'datos_salud', true, 'digital', 'prueba-rls');
    perform public.crm_salud_guardar(v_cuenta, '{"alergias": ["prueba"]}');
    v := (public.crm_salud_leer(v_cuenta) = '{"alergias": ["prueba"]}'::jsonb)::text;
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = 'true' then 'OK      ' else 'FALLA   ' end || '13.5  con consentimiento guarda y lee lo mismo → true · ' || v;

  -- 13.6 Select directo a crm_salud como authenticated
  set local role authenticated;
  begin
    select count(*) into v_n from public.crm_salud;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '13.6  select directo a crm_salud → 42501 · ' || v;

  -- 13.7 Admin sin ver_salud en sus roles
  perform set_config('request.jwt.claims', '', true);
  if exists (select 1 from public.user_roles ur join public.roles ro on ro.name = ur.role
              where ur.user_id = v_admin and 'ver_salud' = any (ro.permissions)) then
    r := r || E'\nOMITIDO 13.7  admin sin ver_salud · la cuenta admin tiene ver_salud en un rol';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      perform public.crm_salud_leer(v_cuenta);
      v := 'leyó';
    exception when others then v := sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '13.7  admin sin ver_salud lee salud → 42501 · ' || v;
  end if;

  -- 13.8 Consentimientos: fecha futura, revocación sellada y nadie los borra
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    insert into public.crm_consentimientos (cuenta_id, tipo, otorgado, medio, version_texto, fecha)
    values (v_cuenta, 'tratamiento_datos', true, 'digital', 'prueba-rls', current_date + 30);
    v_hint := 'entró';
  exception when others then get stacked diagnostics v_hint = pg_exception_hint;
  end;
  begin
    insert into public.crm_consentimientos (cuenta_id, tipo, otorgado, medio, version_texto)
    values (v_cuenta, 'tratamiento_datos', true, 'digital', 'prueba-rls');
    update public.crm_consentimientos set revocado_en = '2000-01-01' where cuenta_id = v_cuenta and tipo = 'tratamiento_datos';
    select count(*) into v_n from public.crm_consentimientos
     where cuenta_id = v_cuenta and tipo = 'tratamiento_datos' and revocado_por = v_miembro and revocado_en > now() - interval '1 hour';
    v := v_n::text;
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    delete from public.crm_consentimientos where cuenta_id = v_cuenta;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v_hint = 'crm_consentimiento_fecha' and v = '1 / 42501' then 'OK      ' else 'FALLA   ' end
       || '13.8  fecha futura, revocar sellado y admin borra consentimientos → crm_consentimiento_fecha / 1 / 42501 · '
       || coalesce(v_hint, 'null') || ' / ' || v;

  -- 13.9 El vigente es el último registrado aunque otro tenga fecha mayor
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    insert into public.crm_consentimientos (cuenta_id, tipo, otorgado, medio, version_texto, fecha)
    values (v_cuenta, 'datos_salud', false, 'digital', 'prueba-rls', current_date - 365);
    perform public.crm_salud_guardar(v_cuenta, '{"alergias": ["prueba"]}');
    v_hint := 'guardó';
  exception when others then get stacked diagnostics v_hint = pg_exception_hint;
  end;
  reset role;
  r := r || E'\n' || case when v_hint = 'salud_sin_consentimiento' then 'OK      ' else 'FALLA   ' end
       || '13.9  negación registrada después con fecha vieja manda → salud_sin_consentimiento · ' || coalesce(v_hint, 'null');

  -- 13.10 Borrar la cuenta como admin: con salud, luego con consentimientos
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    delete from public.crm_cuentas where id = v_cuenta;
    v := 'borró';
  exception when others then get stacked diagnostics v = pg_exception_hint;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  delete from public.crm_salud where cuenta_id = v_cuenta;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    delete from public.crm_cuentas where id = v_cuenta;
    v := v || ' / borró';
  exception when others then get stacked diagnostics v_hint = pg_exception_hint; v := v || ' / ' || v_hint;
  end;
  reset role;
  select count(*) into v_n from public.crm_consentimientos where cuenta_id = v_cuenta;
  r := r || E'\n' || case when v = 'crm_cuenta_con_salud / crm_cuenta_con_consentimientos' and v_n > 0 then 'OK      ' else 'FALLA   ' end
       || '13.10 admin borra persona con salud y luego con consentimientos → crm_cuenta_con_salud / crm_cuenta_con_consentimientos · '
       || v || ' / ' || v_n;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 14) Último administrador: el propio admin, el último y la baja ============
-- Deja a la cuenta admin de prueba como único administrador real (se
-- deshace con todo lo demás) y comprueba que ni sin sesión se le quita.
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.guarda_ultimo_admin()') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 14    último administrador · falta 01b-ultimo-administrador.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 14    último administrador · faltan las cuentas miembro o admin', true);
    return;
  end if;
  if exists (select 1 from public.profiles where id = v_admin and es_servicio) then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 14    último administrador · la cuenta admin de prueba es de servicio y no cuenta', true);
    return;
  end if;

  -- 14.1 El admin se quita su propio admin por la API
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  begin
    delete from public.user_roles where user_id = v_admin and role = 'admin';
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  reset role;
  r := r || E'\n' || case when v = 'admin_propio' then 'OK      ' else 'FALLA   ' end || '14.1  admin se quita su propio admin → admin_propio · ' || v;

  -- 14.2 Sin sesión (service role, instalador) se quita admin a quien no es el último
  perform set_config('request.jwt.claims', '', true);
  insert into public.user_roles (user_id, role) values (v_miembro, 'admin');
  begin
    delete from public.user_roles where user_id = v_miembro and role = 'admin';
    get diagnostics v_n = row_count;
    v := case when v_n = 1 then 'quitó' else v_n || ' filas' end;
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  r := r || E'\n' || case when v = 'quitó' then 'OK      ' else 'FALLA   ' end || '14.2  sin sesión quita admin a quien no es el último → quitó · ' || v;

  -- La cuenta admin de prueba queda como único administrador real
  begin
    delete from public.user_roles where role = 'admin' and user_id <> v_admin;
    v := 'ok';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  if v <> 'ok' then
    perform set_config('rls.res', current_setting('rls.res') || r || E'\nOMITIDO 14.3-8 no se pudo dejar a la cuenta admin de prueba como la última · ' || v, true);
    return;
  end if;

  -- 14.3 Sin sesión, quitar el admin al último
  begin
    delete from public.user_roles where user_id = v_admin and role = 'admin';
    v := 'quitó';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  r := r || E'\n' || case when v = 'ultimo_admin' then 'OK      ' else 'FALLA   ' end || '14.3  sin sesión quita admin al último → ultimo_admin · ' || v;

  -- 14.4 Sin sesión, cambiar su fila admin por otro rol
  begin
    update public.user_roles set role = 'member' where user_id = v_admin and role = 'admin';
    v := 'cambió';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  r := r || E'\n' || case when v = 'ultimo_admin' then 'OK      ' else 'FALLA   ' end || '14.4  sin sesión cambia la fila admin del último → ultimo_admin · ' || v;

  -- 14.5 Sin sesión, marcar al último como cuenta de servicio
  begin
    update public.profiles set es_servicio = true where id = v_admin;
    v := 'marcó';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  r := r || E'\n' || case when v = 'ultimo_admin' then 'OK      ' else 'FALLA   ' end || '14.5  sin sesión marca es_servicio al último → ultimo_admin · ' || v;

  -- 14.6 Sin sesión, vaciar user_roles
  begin
    truncate public.user_roles;
    v := 'vació';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  r := r || E'\n' || case when v = 'ultimo_admin' then 'OK      ' else 'FALLA   ' end || '14.6  sin sesión vacía user_roles → ultimo_admin · ' || v;

  -- 14.7 Con sesión, borrar el propio perfil (auth.uid() lee el claim
  -- aunque el rol sea postgres, que sí tiene delete sobre profiles)
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  begin
    delete from public.profiles where id = v_admin;
    v := 'borró';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = 'borrar_propio' then 'OK      ' else 'FALLA   ' end || '14.7  con sesión borra su propio perfil → borrar_propio · ' || v;

  -- 14.8 Sin sesión, la baja del último en Auth (cae en cascada a user_roles)
  begin
    delete from auth.users where id = v_admin;
    v := 'borró';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  select count(*) into v_n from public.user_roles where user_id = v_admin and role = 'admin';
  r := r || E'\n' || case when v = 'ultimo_admin' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '14.8  sin sesión borra al último en Auth → ultimo_admin / 1 · ' || v || ' / ' || v_n;

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 15) CRM: exportar exige exportar_crm y queda en la auditoría ============
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_m int;
  v_j jsonb;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.crm_exportar(text,text,text,text,uuid,text,boolean)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 15    exportar crm · falta 21c-crm-exportar.sql', true);
    return;
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 15    exportar crm · falta la cuenta miembro', true);
    return;
  end if;

  perform set_config('request.jwt.claims', '', true);
  insert into public.modulos_instalacion (slug, activo) values ('crm', true)
  on conflict (slug) do update set activo = true;
  insert into public.roles (name, permissions) values ('prueba-rls-crm-lector', array['app_crm']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-crm-lector');

  -- 15.1 Lee el CRM pero no tiene exportar_crm (si un rol real de la
  -- cuenta ya lo da, el caso no es un negativo)
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if public.has_perm('exportar_crm') then
    r := r || E'\nOMITIDO 15.1  miembro sin exportar_crm · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    set local role authenticated;
    begin
      perform * from public.crm_exportar();
      v := 'exportó';
    exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
    end;
    reset role;
    r := r || E'\n' || case when v = 'crm_exportar' then 'OK      ' else 'FALLA   ' end || '15.1  miembro con app_crm y sin exportar_crm exporta → crm_exportar · ' || v;
  end if;

  -- 15.2 Con exportar_crm exporta la lista entera en un solo jsonb (sin
  -- la columna total) y la base deja la fila de auditoría con el total
  perform set_config('request.jwt.claims', '', true);
  insert into public.roles (name, permissions) values ('prueba-rls-crm-exportar', array['app_crm', 'exportar_crm']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-crm-exportar');
  insert into public.crm_cuentas (tipo, nombre)
  select 'persona', 'Prueba RLS exportar ' || g from generate_series(1, 3) g;
  select count(*) into v_m from public.audit_log
   where user_id = v_miembro and action = 'crm.exportar' and detail = 'Exportó 3 cuentas';
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    v_j := public.crm_exportar(p_q => 'Prueba RLS exportar');
    v := 'exportó';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) - v_m into v_m from public.audit_log
   where user_id = v_miembro and action = 'crm.exportar' and detail = 'Exportó 3 cuentas';
  v_n := coalesce(jsonb_array_length(v_j -> 'filas'), -1);
  if v = 'exportó' and (v_j ->> 'total' is distinct from '3' or (v_j -> 'filas' -> 0) ? 'total') then
    v := 'filas con total o total distinto';
  end if;
  r := r || E'\n' || case when v = 'exportó' and v_n = 3 and v_m = 1 then 'OK      ' else 'FALLA   ' end || '15.2  miembro con exportar_crm exporta 3 cuentas y deja una fila crm.exportar → exportó / 3 / 1 · ' || v || ' / ' || v_n || ' / ' || v_m;

  -- 15.3 Sin security definer y nada de salud en el código ni en las columnas
  select count(*) into v_n
    from pg_catalog.pg_proc p
   where p.oid = to_regprocedure('public.crm_exportar(text,text,text,text,uuid,text,boolean)')
     and (p.prosecdef or p.prosrc ~* 'salud' or pg_catalog.pg_get_function_result(p.oid) ~* 'salud'
          or p.proretset or p.prorettype <> 'jsonb'::regtype);
  r := r || E'\n' || case when v_n = 0 then 'OK      ' else 'FALLA   ' end || '15.3  crm_exportar sin security definer ni salud y devuelve un solo jsonb → 0 · ' || v_n;

  -- 15.4 Anónimo sin EXECUTE
  v := case when has_function_privilege('anon', 'public.crm_exportar(text,text,text,text,uuid,text,boolean)', 'execute') then 'ejecuta' else 'no' end;
  r := r || E'\n' || case when v = 'no' then 'OK      ' else 'FALLA   ' end || '15.4  anon ejecuta crm_exportar → no · ' || v;

  -- 15.5 Con más de 10 000 cuentas se niega sin exportar ni dejar fila de
  -- auditoría, en vez de entregar un archivo cortado
  insert into public.crm_cuentas (tipo, nombre)
  select 'persona', 'Prueba RLS tope ' || g from generate_series(1, 10001) g;
  select count(*) into v_m from public.audit_log where user_id = v_miembro and action = 'crm.exportar';
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    v_j := public.crm_exportar(p_q => 'Prueba RLS tope');
    v := 'exportó';
  exception when others then get stacked diagnostics v = pg_exception_hint; v := coalesce(nullif(v, ''), sqlstate);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) - v_m into v_m from public.audit_log where user_id = v_miembro and action = 'crm.exportar';
  r := r || E'\n' || case when v = 'crm_exportar_tope' and v_m = 0 then 'OK      ' else 'FALLA   ' end || '15.5  exportar 10 001 cuentas → crm_exportar_tope / 0 · ' || v || ' / ' || v_m;

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 16) Contrato de tabla y moneda: sellos que el cliente no falsea ============
-- Dominios de 00b-contrato-tabla.sql y, con 21d-crm-contrato.sql, el
-- contrato en cuentas y actividades del CRM: el miembro manda autoría,
-- fechas y creado_via falsos y la base los sella; el historial no anota
-- updated_by ni creado_via.
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_m int;
  v_cuenta uuid;
  v_act uuid;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_otro uuid := gen_random_uuid();
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.contrato_sellar()') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 16    contrato de tabla · falta 00b-contrato-tabla.sql', true);
    return;
  end if;

  -- 16.1 Dominios: moneda en minúscula, importe NaN y vía desconocida
  perform set_config('request.jwt.claims', '', true);
  v := '';
  begin
    perform 'cop'::public.codigo_moneda;
    v := v || 'entró';
  exception when others then v := v || sqlstate;
  end;
  begin
    perform 'NaN'::public.importe;
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    perform 'otra'::public.via_creacion;
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    perform 'COP'::public.codigo_moneda, 1234.5::public.importe, 'importacion'::public.via_creacion;
    v := v || ' / válidos';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  r := r || E'\n' || case when v = '23514 / 23514 / 23514 / válidos' then 'OK      ' else 'FALLA   ' end || '16.1  dominios rechazan cop, NaN y una vía desconocida → 23514 ×3 / válidos · ' || v;

  if to_regclass('public.crm_cuentas') is null
     or not exists (select 1 from pg_catalog.pg_trigger g
                     where g.tgrelid = 'public.crm_cuentas'::regclass and g.tgname = 'zz_contrato_sellar') then
    perform set_config('rls.res', current_setting('rls.res') || r || E'\nOMITIDO 16.2-6 contrato en el crm · falta 21d-crm-contrato.sql', true);
    return;
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || r || E'\nOMITIDO 16.2-6 contrato en el crm · falta la cuenta miembro', true);
    return;
  end if;

  insert into public.modulos_instalacion (slug, activo) values ('crm', true)
  on conflict (slug) do update set activo = true;
  insert into public.roles (name, permissions) values ('prueba-rls-contrato', array['app_crm', 'edit_crm']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-contrato');

  -- 16.2 Alta con autoría, fechas y vía mandadas por el cliente
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    insert into public.crm_cuentas (tipo, nombre, created_by, updated_by, created_at, updated_at, creado_via)
    values ('persona', 'Prueba RLS contrato', v_otro, v_otro, '2000-01-01', '2000-01-01', 'importacion')
    returning id into v_cuenta;
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.crm_cuentas
   where id = v_cuenta and created_by = v_miembro and updated_by = v_miembro
     and created_at = now() and updated_at = now() and creado_via = 'importacion';
  r := r || E'\n' || case when v = 'entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '16.2  miembro crea una cuenta con autoría y fechas falsas → entró / 1 sellada · ' || v || ' / ' || v_n;

  if v_cuenta is null then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('rls.res', current_setting('rls.res') || r || E'\nOMITIDO 16.3-6 contrato en el crm · no se creó la cuenta de prueba', true);
    return;
  end if;

  -- 16.3 Cambio que intenta reescribir autoría, fecha de alta y vía
  set local role authenticated;
  begin
    update public.crm_cuentas
       set nombre = 'Prueba RLS contrato 2', created_by = v_otro, created_at = '2000-01-01',
           creado_via = 'api', updated_by = v_otro
     where id = v_cuenta;
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.crm_cuentas
   where id = v_cuenta and created_by = v_miembro and updated_by = v_miembro
     and created_at = now() and creado_via = 'importacion';
  r := r || E'\n' || case when v = '1 filas' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '16.3  miembro cambia la cuenta y reescribe autoría y vía → 1 filas / 1 sin cambio · ' || v || ' / ' || v_n;

  -- 16.4 Sin sesión (service role, instalador): updated_by queda null y
  -- created_by se conserva
  perform set_config('request.jwt.claims', '', true);
  update public.crm_cuentas set nombre = 'Prueba RLS contrato 3' where id = v_cuenta;
  select count(*) into v_n from public.crm_cuentas where id = v_cuenta and updated_by is null and created_by = v_miembro;
  r := r || E'\n' || case when v_n = 1 then 'OK      ' else 'FALLA   ' end || '16.4  sin sesión cambia la cuenta → updated_by null y created_by intacto · ' || v_n;

  -- 16.5 El historial no anota updated_by ni creado_via: los dos cambios de
  -- nombre quedan con campos = {nombre}
  select count(*) into v_n from public.crm_cambios
   where entidad = 'cuenta' and entidad_id = v_cuenta
     and (campos && array['updated_by', 'creado_via', 'updated_at']
          or coalesce(despues, '{}') ?| array['updated_by', 'creado_via']
          or coalesce(antes, '{}') ?| array['updated_by', 'creado_via']);
  select count(*) into v_m from public.crm_cambios
   where entidad = 'cuenta' and entidad_id = v_cuenta and operacion = 'update' and campos = array['nombre'];
  r := r || E'\n' || case when v_n = 0 and v_m = 2 then 'OK      ' else 'FALLA   ' end || '16.5  historial sin updated_by ni creado_via; dos cambios de nombre → 0 / 2 · ' || v_n || ' / ' || v_m;

  -- 16.6 Actividad: autor_id y updated_by sellados, vía manual por defecto
  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  begin
    insert into public.crm_actividades (tipo, cuenta_id, asunto, autor_id, updated_by)
    values ('nota', v_cuenta, 'Prueba RLS contrato', v_otro, v_otro)
    returning id into v_act;
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.crm_actividades
   where id = v_act and autor_id = v_miembro and updated_by = v_miembro and creado_via = 'manual';
  r := r || E'\n' || case when v = 'entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '16.6  miembro crea una actividad con autor falso → entró / 1 sellada · ' || v || ' / ' || v_n;

  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 17) Numeración: series del servidor y contador cerrado a la API ============
-- 09b-numeracion.sql: sin huecos, una transacción deshecha no deja hueco y
-- el tope y la vigencia fallan cerrado; con huecos, el número entregado no
-- vuelve; una serie sin huecos no se numera suelta por la API. Un miembro
-- sin gestionar_series no ve ni crea series ni ejecuta series_siguiente;
-- un administrador crea una serie pero no escribe su contador (PP-DEC-25).
-- Con reinicio, un primer número del periodo nuevo deshecho no repite
-- números del anterior; sin fecha, cuenta el día de la instalación y no el
-- de la sesión.
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_hoy date;
  v_zona text;
  v_tz text;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.series_siguiente(text,date)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 17    numeración · falta 09b-numeracion.sql', true);
    return;
  end if;

  -- Series de prueba, sin sesión (como el servidor)
  perform set_config('request.jwt.claims', '', true);
  insert into public.series (clave, prefijo, relleno, tope, modo) values ('prueba_rls_sin', 'F-', 4, 2, 'sin_huecos');
  insert into public.series (clave, prefijo, relleno, modo) values ('prueba_rls_con', 'C-', 3, 'con_huecos');

  -- 17.1 Sin huecos: el número de una transacción deshecha se vuelve a dar
  v := public.series_siguiente('prueba_rls_sin');
  begin
    perform public.series_siguiente('prueba_rls_sin');
    raise exception using errcode = 'P0004';
  exception when sqlstate 'P0004' then
    null;
  end;
  v := v || ' / ' || public.series_siguiente('prueba_rls_sin');
  r := r || E'\n' || case when v = 'F-0001 / F-0002' then 'OK      ' else 'FALLA   ' end || '17.1  sin huecos: uno, otro deshecho, otro → F-0001 / F-0002 · ' || v;

  -- 17.2 Tope agotado y fuera de vigencia: no entrega número
  begin
    perform public.series_siguiente('prueba_rls_sin');
    v := 'entregó';
  exception when others then v := sqlstate;
  end;
  update public.series set tope = null, vigente_desde = current_date + 1 where clave = 'prueba_rls_sin';
  begin
    perform public.series_siguiente('prueba_rls_sin');
    v := v || ' / entregó';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  r := r || E'\n' || case when v = '54000 / 22023' then 'OK      ' else 'FALLA   ' end || '17.2  sin huecos con tope agotado y fuera de vigencia → 54000 / 22023 · ' || v;

  -- 17.3 Con huecos: el número de una transacción deshecha no vuelve
  v := public.series_siguiente('prueba_rls_con');
  begin
    perform public.series_siguiente('prueba_rls_con');
    raise exception using errcode = 'P0004';
  exception when sqlstate 'P0004' then
    null;
  end;
  v := v || ' / ' || public.series_siguiente('prueba_rls_con');
  r := r || E'\n' || case when v = 'C-001 / C-003' then 'OK      ' else 'FALLA   ' end || '17.3  con huecos: uno, otro deshecho, otro → C-001 / C-003 · ' || v;

  -- 17.4 Una serie sin huecos pedida directa por la API se niega, también
  -- con un prefijo del proxy delante de la ruta
  perform set_config('request.path', '/rpc/series_siguiente', true);
  begin
    perform public.series_siguiente('prueba_rls_sin');
    v := 'entregó';
  exception when others then v := sqlstate;
  end;
  perform set_config('request.path', '/rest/v1/rpc/series_siguiente', true);
  begin
    perform public.series_siguiente('prueba_rls_sin');
    v := v || ' / entregó';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  perform set_config('request.path', '', true);
  r := r || E'\n' || case when v = '42501 / 42501' then 'OK      ' else 'FALLA   ' end || '17.4  sin huecos por /rpc/ y /rest/v1/rpc/series_siguiente → 42501 / 42501 · ' || v;

  if v_miembro is null then
    r := r || E'\nOMITIDO 17.5  numeración del miembro · falta la cuenta miembro';
  else
    -- 17.5 Miembro sin gestionar_series: no ve, no crea, no numera
    perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    select count(*) into v_n from public.series;
    begin
      insert into public.series (clave, modo) values ('prueba_rls_miembro', 'con_huecos');
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    begin
      perform public.series_siguiente('prueba_rls_con');
      v := v || ' / entregó';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v_n = 0 and v = '42501 / 42501' then 'OK      ' else 'FALLA   ' end || '17.5  miembro ve, crea y numera series → 0 / 42501 / 42501 · ' || v_n || ' / ' || v;
  end if;

  if v_admin is null then
    r := r || E'\nOMITIDO 17.6  numeración del administrador · falta la cuenta admin';
  else
    -- 17.6 Administrador: crea una serie, no escribe el contador ni numera
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      insert into public.series (clave, prefijo, modo) values ('prueba_rls_admin', 'A-', 'sin_huecos');
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    begin
      update public.series set actual = 99 where clave = 'prueba_rls_admin';
      v := v || ' / cambió';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      perform public.series_siguiente('prueba_rls_admin');
      v := v || ' / entregó';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = 'entró / 42501 / 42501' then 'OK      ' else 'FALLA   ' end || '17.6  admin crea serie, escribe actual y numera → entró / 42501 / 42501 · ' || v;
  end if;

  -- 17.7 Con reinicio anual: el primer número de 2027 deshecho no reinicia
  -- 2026; una fecha de 2026 sigue su cuenta y 2027 empieza en 001
  perform set_config('request.jwt.claims', '', true);
  insert into public.series (clave, prefijo, relleno, reinicio, modo) values ('prueba_rls_anual', 'C-', 3, 'anual', 'con_huecos');
  v := public.series_siguiente('prueba_rls_anual', date '2026-12-30');
  v := v || ' / ' || public.series_siguiente('prueba_rls_anual', date '2026-12-31');
  begin
    perform public.series_siguiente('prueba_rls_anual', date '2027-01-02');
    raise exception using errcode = 'P0004';
  exception when sqlstate 'P0004' then
    null;
  end;
  v := v || ' / ' || public.series_siguiente('prueba_rls_anual', date '2026-12-31');
  v := v || ' / ' || public.series_siguiente('prueba_rls_anual', date '2027-01-02');
  r := r || E'\n' || case when v = 'C-2026-001 / C-2026-002 / C-2026-003 / C-2027-001' then 'OK      ' else 'FALLA   ' end || '17.7  anual: 2026, 2026, 2027 deshecho, 2026, 2027 → C-2026-001 / 002 / 003 / C-2027-001 · ' || v;

  -- 17.8 Sin fecha cuenta el día de la instalación: con la sesión en una
  -- zona en la que ya (o aún) es otro día, una serie vigente solo hoy
  -- entrega número
  v_hoy := (now() at time zone public.zona_instalacion())::date;
  v_zona := case when (now() at time zone 'Pacific/Kiritimati')::date <> v_hoy then 'Pacific/Kiritimati' else 'Etc/GMT+12' end;
  insert into public.series (clave, prefijo, relleno, vigente_desde, vigente_hasta, modo) values ('prueba_rls_hoy', 'H-', 3, v_hoy, v_hoy, 'sin_huecos');
  v_tz := current_setting('timezone');
  perform set_config('timezone', v_zona, true);
  begin
    v := public.series_siguiente('prueba_rls_hoy');
  exception when others then v := sqlstate;
  end;
  perform set_config('timezone', v_tz, true);
  r := r || E'\n' || case when v = 'H-001' then 'OK      ' else 'FALLA   ' end || '17.8  sin fecha, sesión en ' || v_zona || ', serie vigente solo hoy → H-001 · ' || v;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 18) Máquina de estados: transición, permiso y conflicto ============
-- 09c-estados.sql sobre una entidad de ejemplo con una tabla temporal (se
-- deshace con todo): nace en su estado inicial; una transición del
-- catálogo con su permiso cambia el estado y queda en la auditoría; una
-- fuera del catálogo, sin permiso o con el estado esperado ya cambiado
-- (otro llegó antes) se niega; un update directo del estado también; solo
-- se borra en borrador, y el administrador no tiene excepción (PP-DEC-26).
do $$
declare
  r text := '';
  v text;
  v_n int;
  v_m int;
  v_id uuid;
  v_otro uuid;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.aplicar_transicion(text,uuid,text,text)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 18    máquina de estados · falta 09c-estados.sql', true);
    return;
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 18    máquina de estados · falta la cuenta miembro', true);
    return;
  end if;

  -- Entidad de ejemplo, como postgres
  perform set_config('request.jwt.claims', '', true);
  create temp table prueba_rls_estados (id uuid primary key default gen_random_uuid(), estado text not null default 'borrador');
  grant select, insert, update, delete on prueba_rls_estados to authenticated;
  perform public.estados_registrar('prueba_rls', 'prueba_rls_estados'::regclass);
  insert into public.estados (entidad, clave, nombre, categoria, inicial, orden) values
    ('prueba_rls', 'borrador', 'Borrador', 'borrador', true, 1),
    ('prueba_rls', 'aprobado', 'Aprobado', 'aprobado', false, 2),
    ('prueba_rls', 'anulado', 'Anulado', 'anulado', false, 3);
  insert into public.estados_transiciones (entidad, desde, hacia, permiso) values
    ('prueba_rls', 'borrador', 'aprobado', 'prueba_rls_aprobar'),
    ('prueba_rls', 'borrador', 'anulado', 'prueba_rls_anular');
  insert into public.roles (name, permissions) values ('prueba-rls-estados', array['prueba_rls_aprobar']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-estados');

  perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;

  -- 18.1 Alta fuera del estado inicial se niega; en borrador entra
  begin
    insert into prueba_rls_estados (estado) values ('aprobado');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  begin
    insert into prueba_rls_estados (estado) values ('borrador') returning id into v_id;
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  r := r || E'\n' || case when v = '23514 / entró' then 'OK      ' else 'FALLA   ' end || '18.1  alta en aprobado y en borrador → 23514 / entró · ' || v;

  -- 18.2 Transición válida con su permiso: cambia y deja una fila en la auditoría
  begin
    perform public.aplicar_transicion('prueba_rls', v_id, 'borrador', 'aprobado');
    v := 'aplicó';
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from prueba_rls_estados where id = v_id and estado = 'aprobado';
  select count(*) into v_m from public.audit_log
   where action = 'estados.transicion' and entity = 'prueba_rls' and entity_id = v_id::text and user_id = v_miembro;
  r := r || E'\n' || case when v = 'aplicó' and v_n = 1 and v_m = 1 then 'OK      ' else 'FALLA   ' end || '18.2  miembro aplica borrador → aprobado → aplicó / 1 aprobado / 1 en auditoría · ' || v || ' / ' || v_n || ' / ' || v_m;

  set local role authenticated;
  -- 18.3 Transición que no está en el catálogo
  begin
    perform public.aplicar_transicion('prueba_rls', v_id, 'aprobado', 'borrador');
    v := 'aplicó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '22023' then 'OK      ' else 'FALLA   ' end || '18.3  aprobado → borrador, fuera del catálogo → 22023 · ' || v;

  -- 18.4 Permiso faltante: borrador → anulado exige prueba_rls_anular
  insert into prueba_rls_estados (estado) values ('borrador') returning id into v_otro;
  begin
    perform public.aplicar_transicion('prueba_rls', v_otro, 'borrador', 'anulado');
    v := 'aplicó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '18.4  borrador → anulado sin su permiso → 42501 · ' || v;

  -- 18.5 Conflicto: se espera borrador, pero otro ya lo pasó a aprobado
  begin
    perform public.aplicar_transicion('prueba_rls', v_id, 'borrador', 'aprobado');
    v := 'aplicó';
  exception when others then v := sqlstate;
  end;
  r := r || E'\n' || case when v = '40001' then 'OK      ' else 'FALLA   ' end || '18.5  borrador → aprobado sobre uno ya aprobado → 40001 · ' || v;

  -- 18.6 Update directo del estado
  begin
    update prueba_rls_estados set estado = 'anulado' where id = v_otro;
    v := 'cambió';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '18.6  miembro cambia el estado con un update directo → 42501 · ' || v;

  if v_admin is null then
    r := r || E'\nOMITIDO 18.7  administrador sin excepción · falta la cuenta admin';
  else
    -- 18.7 Administrador: ni fuera del catálogo ni con un update directo
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      perform public.aplicar_transicion('prueba_rls', v_id, 'aprobado', 'anulado');
      v := 'aplicó';
    exception when others then v := sqlstate;
    end;
    begin
      update prueba_rls_estados set estado = 'borrador' where id = v_id;
      v := v || ' / cambió';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '22023 / 42501' then 'OK      ' else 'FALLA   ' end || '18.7  admin: aprobado → anulado y update directo → 22023 / 42501 · ' || v;
  end if;

  if v_admin is null then
    r := r || E'\nOMITIDO 18.8  borrado fuera de borrador · falta la cuenta admin';
  else
    -- 18.8 Borrar: un aprobado no, ni el miembro ni el administrador; un
    -- borrador sí
    perform set_config('request.jwt.claims', json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    begin
      delete from prueba_rls_estados where id = v_id;
      v := 'borró';
    exception when others then v := sqlstate;
    end;
    begin
      delete from prueba_rls_estados where id = v_otro;
      get diagnostics v_n = row_count;
      v := v || ' / borró ' || v_n;
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated;
    begin
      delete from prueba_rls_estados where id = v_id;
      v := v || ' / borró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '42501 / borró 1 / 42501' then 'OK      ' else 'FALLA   ' end || '18.8  miembro borra aprobado y borrador, admin borra aprobado → 42501 / borró 1 / 42501 · ' || v;
  end if;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 19) Productos: catálogo, código, unidades, impuestos, historial e importación ============
-- 22-catalogo.sql con el módulo activo en la transacción (se deshace),
-- roles de prueba app_productos y edit_productos para el miembro, unidades,
-- una clase y una tabla de líneas propias de la prueba (en public: una
-- temporal no admite llaves hacia una tabla permanente). Los códigos y
-- nombres de prueba llevan PRUEBA-RLS para no chocar con el catálogo de la
-- instalación.
do $$
declare
  r text := '';
  v text;
  w text;
  v_n int;
  v_m int;
  v_k int;
  v_j jsonb;
  v_filas jsonb;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_jm text := json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text;
  v_ja text := json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text;
  v_otro uuid := gen_random_uuid();
  v_moneda text;
  v_otra_moneda text;
  v_prefijo text;
  v_relleno int;
  v_l1 bigint;
  v_l2 bigint;
  v_cod text;
  v_cod2 text;
  v_ocupado text;
  v_serie text;
  v_tope text;
  v_t0 timestamptz;
  v_ms int;
  v_p1 uuid;
  v_p5 uuid;
  v_p6 uuid;
  v_p7 uuid;
  v_p8a uuid;
  v_p8b uuid;
  v_p9 uuid;
  v_p10 uuid;
  v_linea uuid;
  v_cat_a uuid;
  v_cat_b uuid;
  v_cat_x uuid;
  v_cat_x1 uuid;
  v_cat_x2 uuid;
  v_cat_arch uuid;
  v_arch uuid;
  v_libre uuid;
  v_pb uuid;
  v_pc uuid;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.productos') is null or to_regprocedure('public.productos_importar(jsonb,boolean)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 19    productos · falta 22-catalogo.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 19    productos · faltan las cuentas miembro o admin', true);
    return;
  end if;

  -- Datos de prueba, como postgres
  perform set_config('request.jwt.claims', '', true);
  insert into public.modulos_instalacion (slug, activo) values ('productos', true)
  on conflict (slug) do update set activo = true;
  insert into public.roles (name, permissions) values ('prueba-rls-prod-ver', array['app_productos']);
  insert into public.roles (name, permissions) values ('prueba-rls-prod-edit', array['app_productos', 'edit_productos']);
  insert into public.roles (name, permissions) values ('prueba-rls-prod-inv', array['app_inventario']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-ver');
  insert into public.productos_unidades (clave, nombre, decimales) values
    ('prueba_rls_caja', 'Prueba RLS caja', 0), ('prueba_rls_otra', 'Prueba RLS otra', 0), ('prueba_rls_fina', 'Prueba RLS fina', 3);
  insert into public.productos_impuestos (clave, nombre, tipo, tratamiento, porcentaje) values ('prueba_rls_iva', 'Prueba RLS IVA', 'iva', 'gravado', 7);
  select i.moneda_base into v_moneda from public.instalacion i where i.id = 1;
  v_otra_moneda := case when v_moneda = 'USD' then 'EUR' else 'USD' end;
  create table public.prueba_rls_lineas (id uuid primary key default gen_random_uuid());
  alter table public.prueba_rls_lineas disable row level security;
  perform public.productos_aplicar_linea('public.prueba_rls_lineas', 'inventario', true);
  grant select, insert, update on public.prueba_rls_lineas to authenticated;

  -- 19.1 Con app_productos lee y no crea (si un rol real de la cuenta ya da
  -- edit_productos, el caso no es un negativo)
  perform set_config('request.jwt.claims', v_jm, true);
  if public.has_perm('edit_productos') then
    r := r || E'\nOMITIDO 19.1  miembro sin edit_productos · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    set local role authenticated;
    begin
      select count(*) into v_n from public.productos;
      v := 'lee';
    exception when others then v := sqlstate;
    end;
    begin
      insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-1', 'Prueba RLS lectura');
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = 'lee / 42501' then 'OK      ' else 'FALLA   ' end || '19.1  miembro con app_productos lee y crea → lee / 42501 · ' || v;
  end if;

  perform set_config('request.jwt.claims', '', true);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-edit');
  perform set_config('request.jwt.claims', v_jm, true);

  -- 19.2 Código « Prueba-RLS-ab 12 » y autoría falsa: normalizado y sellado
  set local role authenticated;
  begin
    insert into public.productos (codigo, nombre, created_by, updated_by, creado_via)
    values (' Prueba-RLS-ab 12 ', 'Prueba RLS producto', v_otro, v_otro, 'manual') returning id into v_p1;
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.productos
   where id = v_p1 and codigo = 'PRUEBA-RLS-AB12' and created_by = v_miembro and updated_by = v_miembro and creado_via = 'manual';
  r := r || E'\n' || case when v = 'entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '19.2  miembro con edit_productos crea con código sin normalizar y autoría falsa → entró / 1 normalizado y sellado · ' || v || ' / ' || v_n;

  -- 19.3 Otro alta con el mismo código escrito distinto
  set local role authenticated;
  begin
    insert into public.productos (codigo, nombre) values ('prueba-rls-AB12', 'Prueba RLS repetido');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '23505' then 'OK      ' else 'FALLA   ' end || '19.3  alta con el mismo código normalizado → 23505 · ' || v;

  -- 19.4 Alta sin código: el de la serie; con el siguiente número ya usado
  -- como código manual, el siguiente libre
  perform set_config('request.jwt.claims', '', true);
  select s.prefijo, s.relleno into v_prefijo, v_relleno from public.series s where s.clave = 'producto';
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    insert into public.productos (nombre) values ('Prueba RLS automático') returning codigo into v_cod;
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select last_value into v_l1 from public.serie_producto;
  v := v || case when v_cod = upper(regexp_replace(v_prefijo || lpad(v_l1::text, greatest(v_relleno, char_length(v_l1::text)), '0'), '[[:space:]]', '', 'g'))
                 then ' serie' else ' otro' end;
  v_ocupado := upper(regexp_replace(v_prefijo || lpad((v_l1 + 1)::text, greatest(v_relleno, char_length((v_l1 + 1)::text)), '0'), '[[:space:]]', '', 'g'));
  insert into public.productos (codigo, nombre) values (v_ocupado, 'Prueba RLS ocupa el siguiente') on conflict do nothing;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    insert into public.productos (nombre) values ('Prueba RLS automático 2') returning codigo into v_cod2;
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select last_value into v_l2 from public.serie_producto;
  v := v || case when v_l2 > v_l1 + 1 and v_cod2 is distinct from v_ocupado
                   and v_cod2 = upper(regexp_replace(v_prefijo || lpad(v_l2::text, greatest(v_relleno, char_length(v_l2::text)), '0'), '[[:space:]]', '', 'g'))
                 then ' saltó' else ' no saltó' end;
  r := r || E'\n' || case when v = 'entró serie / entró saltó' then 'OK      ' else 'FALLA   ' end || '19.4  alta sin código y alta con el siguiente número ocupado → entró serie / entró saltó · ' || v;

  -- 19.5 Sin impuesto y con precio sin moneda: la predeterminada y la base;
  -- luego impuesto nulo en un cambio
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    insert into public.productos (codigo, nombre, precio_lista) values ('PRUEBA-RLS-5', 'Prueba RLS precio', 1000) returning id into v_p5;
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  begin
    update public.productos set impuesto = null where id = v_p5;
    v := v || ' / cambió';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  select count(*) into v_n from public.productos p
   where p.id = v_p5 and p.precio_lista_moneda = v_moneda
     and p.impuesto = (select i.clave from public.productos_impuestos i where i.predeterminado and i.archivado_en is null);
  r := r || E'\n' || case when v = 'entró / 23502' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '19.5  alta sin impuesto ni moneda y cambio con impuesto nulo → entró / 23502 / 1 con predeterminada y moneda base · ' || v || ' / ' || v_n;

  -- 19.6 Precio negativo, otra moneda, moneda sin precio; un producto con
  -- precio en una moneda que dejó de ser la base se sigue renombrando
  set local role authenticated;
  begin
    insert into public.productos (codigo, nombre, precio_lista) values ('PRUEBA-RLS-6A', 'Prueba RLS negativo', -1);
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.productos (codigo, nombre, precio_lista, precio_lista_moneda) values ('PRUEBA-RLS-6B', 'Prueba RLS otra moneda', 10, v_otra_moneda);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.productos (codigo, nombre, precio_lista_moneda) values ('PRUEBA-RLS-6C', 'Prueba RLS moneda sin precio', v_moneda);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  insert into public.productos (codigo, nombre, precio_lista) values ('PRUEBA-RLS-6D', 'Prueba RLS base cambiada', 10) returning id into v_p6;
  update public.instalacion set moneda_base = v_otra_moneda where id = 1;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.productos set nombre = 'Prueba RLS base cambiada 2' where id = v_p6;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  -- Cambiar solo el precio lo deja en la moneda base nueva
  begin
    update public.productos set precio_lista = 20 where id = v_p6;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || sqlstate || ' ' || w;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.productos p where p.id = v_p6 and p.precio_lista = 20 and p.precio_lista_moneda = v_otra_moneda;
  v := v || ' / ' || v_n;
  update public.instalacion set moneda_base = v_moneda where id = 1;
  r := r || E'\n' || case when v = '23514 / 23514 / 23514 / 1 filas / 1 filas / 1' then 'OK      ' else 'FALLA   ' end || '19.6  precio negativo, otra moneda, moneda sin precio, renombrar y cambiar el precio con la base cambiada → 23514 ×3 / 1 filas / 1 filas / 1 en la base nueva · ' || v;

  -- 19.7 Conversiones: factor 0, la unidad base, factor inexacto y 0.001
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-7', 'Prueba RLS conversiones') returning id into v_p7;
  begin
    insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p7, 'prueba_rls_caja', 0);
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p7, 'und', 2);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p7, 'prueba_rls_otra', 0.083333);
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || sqlstate || ' ' || w;
  end;
  begin
    insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p7, 'prueba_rls_fina', 0.001);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '23514 / 23514 / 23514 productos_factor_inexacto / entró' then 'OK      ' else 'FALLA   ' end || '19.7  conversión con factor 0, a la base, 0.083333 y 0.001 → 23514 / 23514 / 23514 productos_factor_inexacto / entró · ' || v;

  -- 19.8 Cambiar la unidad base: con conversiones, con precio, con una línea
  -- y sin nada de eso
  set local role authenticated;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-8A', 'Prueba RLS en uso') returning id into v_p8a;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-8B', 'Prueba RLS libre') returning id into v_p8b;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  insert into public.prueba_rls_lineas (producto_id, cantidad) values (v_p8a, 1);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  v := '';
  foreach w in array array[v_p7::text, v_p5::text, v_p8a::text] loop
    begin
      update public.productos set unidad_base = 'prueba_rls_caja' where id = w::uuid;
      v := v || 'cambió / ';
    exception when others then get stacked diagnostics v_cod = pg_exception_hint; v := v || sqlstate || ' ' || v_cod || ' / ';
    end;
  end loop;
  begin
    update public.productos set unidad_base = 'prueba_rls_caja' where id = v_p8b;
    get diagnostics v_n = row_count;
    v := v || v_n || ' filas';
  exception when others then v := v || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '23514 productos_unidad_con_conversiones / 23514 productos_unidad_con_precio / 23514 productos_unidad_en_uso / 1 filas' then 'OK      ' else 'FALLA   ' end || '19.8  cambiar la unidad base con conversiones, con precio, con una línea y libre → 23514 ×3 / 1 filas · ' || v;

  -- 19.9 productos_factor; una línea con factor y nombre falsos guarda los
  -- del catálogo, y corregir luego el factor del catálogo no la cambia
  set local role authenticated;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-9', 'Prueba RLS factor') returning id into v_p9;
  insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p9, 'prueba_rls_caja', 12);
  begin
    v := trim_scale(public.productos_factor(v_p9, 'und'))::text || ' / ' || trim_scale(public.productos_factor(v_p9, 'prueba_rls_caja'))::text;
  exception when others then v := sqlstate;
  end;
  begin
    perform public.productos_factor(v_p9, 'prueba_rls_otra');
    v := v || ' / dio factor';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  insert into public.prueba_rls_lineas (producto_id, producto_codigo, producto_nombre, unidad, factor, cantidad)
  values (v_p9, 'FALSO', 'Nombre falso', 'prueba_rls_caja', 99, 2) returning id into v_linea;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  update public.productos_conversiones set factor = 10 where producto_id = v_p9 and unidad = 'prueba_rls_caja';
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n
    from public.prueba_rls_lineas l
    join public.productos p on p.id = l.producto_id
    join public.productos_impuestos i on i.clave = p.impuesto
   where l.id = v_linea and l.factor = 12 and l.cantidad_base = 24 and l.producto_nombre = 'Prueba RLS factor'
     and l.producto_codigo = 'PRUEBA-RLS-9' and l.impuesto = p.impuesto and l.porcentaje_impuesto = i.porcentaje;
  r := r || E'\n' || case when v = '1 / 12 / 22023' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '19.9  factor de la base, de caja y sin conversión; línea con copias del catálogo que no cambian → 1 / 12 / 22023 / 1 · ' || v || ' / ' || v_n;

  -- 19.10 Borrar: el miembro no; el administrador sí, con historial del
  -- producto y de su conversión y una fila en la auditoría
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-10', 'Prueba RLS borrar') returning id into v_p10;
  insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p10, 'prueba_rls_caja', 6);
  begin
    delete from public.productos where id = v_p10;
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    delete from public.productos where id = v_p10;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) filter (where c.entidad = 'producto' and c.antes ? 'codigo' and c.autor_id = v_admin),
         count(*) filter (where c.entidad = 'conversion' and c.antes ->> 'unidad' = 'prueba_rls_caja')
    into v_n, v_m
    from public.productos_cambios c where c.entidad_id = v_p10::text and c.operacion = 'delete';
  select count(*) into v_k from public.audit_log a where a.action = 'productos.delete' and a.entity_id = v_p10::text;
  v := v || ' / ' || v_n || ' / ' || v_m || ' / ' || v_k;
  r := r || E'\n' || case when v = '0 filas / 1 filas / 1 / 1 / 1' then 'OK      ' else 'FALLA   ' end || '19.10 miembro y admin borran un producto; historial del producto y su conversión y auditoría → 0 filas / 1 filas / 1 / 1 / 1 · ' || v;

  -- 19.11 Unidades: la clave por la API y sin sesión, una en uso, und y las
  -- columnas que la API no escribe
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    update public.productos_unidades set clave = 'prueba_rls_nueva' where clave = 'prueba_rls_otra';
    v := 'cambió';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  begin
    update public.productos_unidades set clave = 'prueba_rls_nueva' where clave = 'prueba_rls_otra';
    v := v || ' / cambió';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    delete from public.productos_unidades where clave = 'prueba_rls_caja';
    v := v || ' / borró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    delete from public.productos_unidades where clave = 'und';
    v := v || ' / borró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.productos_unidades set sistema = false where clave = 'und';
    v := v || ' / cambió';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.productos_unidades (clave, nombre, sistema) values ('prueba_rls_sis', 'Prueba RLS sistema', true);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    update public.productos_unidades set codigo_dian = 'ZZ' where clave = 'prueba_rls_fina';
    v := v || ' / cambió';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501 / 23514 / 23503 / 23514 / 42501 / 42501 / 42501' then 'OK      ' else 'FALLA   ' end || '19.11 clave por la API y sin sesión, unidad en uso, und, sistema y codigo_dian → 42501 / 23514 / 23503 / 23514 / 42501 ×3 · ' || v;

  -- 19.12 Clases de impuesto: el miembro no crea; una segunda predeterminada
  -- a mano choca; desmarcar la única falla al confirmar;
  -- productos_impuesto_predeterminar deja una sola; el tratamiento no cambia
  set local role authenticated;
  begin
    insert into public.productos_impuestos (clave, nombre, tipo, tratamiento, porcentaje) values ('prueba_rls_miembro', 'Prueba RLS miembro', 'iva', 'gravado', 1);
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    update public.productos_impuestos set predeterminado = true where clave = 'prueba_rls_iva';
    v := v || ' / cambió';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    update public.productos_impuestos set predeterminado = false where predeterminado and archivado_en is null;
    set constraints public.productos_impuestos_predeterminado immediate;
    v := v || ' / confirmó';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  set constraints public.productos_impuestos_predeterminado deferred;
  begin
    perform public.productos_impuesto_predeterminar('prueba_rls_iva');
    set constraints public.productos_impuestos_predeterminado immediate;
    select count(*) into v_n from public.productos_impuestos i where i.predeterminado and i.archivado_en is null and i.clave = 'prueba_rls_iva';
    select count(*) into v_m from public.productos_impuestos i where i.predeterminado and i.archivado_en is null;
    v := v || ' / ' || v_n || ' de ' || v_m;
  exception when others then v := v || ' / ' || sqlstate;
  end;
  set constraints public.productos_impuestos_predeterminado deferred;
  begin
    update public.productos_impuestos set tratamiento = 'exento', porcentaje = 0 where clave = 'prueba_rls_iva';
    v := v || ' / cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || sqlstate || ' ' || w;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501 / 23505 / 23514 / 1 de 1 / 23514 productos_clase_inmutable' then 'OK      ' else 'FALLA   ' end || '19.12 miembro crea clase, segunda predeterminada, sin predeterminada, predeterminar y cambio de tratamiento → 42501 / 23505 / 23514 / 1 de 1 / 23514 productos_clase_inmutable · ' || v;

  -- 19.13 Categorías: ciclo, archivar con hija activa y un subárbol de tres
  -- niveles bajo una de nivel 2
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.productos_categorias (nombre) values ('Prueba RLS A') returning id into v_cat_a;
  insert into public.productos_categorias (nombre, padre_id) values ('Prueba RLS B', v_cat_a) returning id into v_cat_b;
  insert into public.productos_categorias (nombre) values ('Prueba RLS X') returning id into v_cat_x;
  insert into public.productos_categorias (nombre, padre_id) values ('Prueba RLS X1', v_cat_x) returning id into v_cat_x1;
  insert into public.productos_categorias (nombre, padre_id) values ('Prueba RLS X2', v_cat_x1) returning id into v_cat_x2;
  v := '';
  begin
    update public.productos_categorias set padre_id = v_cat_b where id = v_cat_a;
    v := v || 'cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || sqlstate || ' ' || w;
  end;
  begin
    update public.productos_categorias set archivado_en = now() where id = v_cat_a;
    v := v || ' / cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || sqlstate || ' ' || w;
  end;
  begin
    update public.productos_categorias set padre_id = v_cat_b where id = v_cat_x;
    v := v || ' / cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || sqlstate || ' ' || w;
  end;
  reset role;
  r := r || E'\n' || case when v = '23514 productos_categoria_ciclo / 23514 productos_categoria_con_hijas / 23514 productos_categoria_profundidad' then 'OK      ' else 'FALLA   ' end || '19.13 categoría en ciclo, archivar con hija activa y mover tres niveles bajo el nivel 2 → 23514 ciclo / con_hijas / profundidad · ' || v;

  -- 19.14 Historial: precio sin updated_by ni creado_via, nombre de una
  -- unidad con su clave, y el miembro no escribe el historial
  set local role authenticated;
  update public.productos set precio_lista = 1200 where id = v_p5;
  update public.productos_unidades set nombre = 'Prueba RLS caja grande' where clave = 'prueba_rls_caja';
  begin
    insert into public.productos_cambios (entidad, entidad_id, operacion) values ('producto', v_p5::text, 'delete');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.productos_cambios c
   where c.entidad = 'producto' and c.entidad_id = v_p5::text and c.operacion = 'update' and c.campos = array['precio_lista']
     and not (coalesce(c.despues, '{}') ?| array['updated_by', 'creado_via', 'updated_at'])
     and not (coalesce(c.antes, '{}') ?| array['updated_by', 'creado_via', 'updated_at']);
  select count(*) into v_m from public.productos_cambios c
   where c.entidad = 'unidad' and c.entidad_id = 'prueba_rls_caja' and c.operacion = 'update' and c.campos = array['nombre'];
  r := r || E'\n' || case when v_n = 1 and v_m = 1 and v = '42501' then 'OK      ' else 'FALLA   ' end || '19.14 historial del precio y del nombre de una unidad; miembro escribe el historial → 1 / 1 / 42501 · ' || v_n || ' / ' || v_m || ' / ' || v;

  -- 19.15 Con solo app_inventario e inventario activo: lee el catálogo, no
  -- el historial. 19.23: y crea una línea, con las copias del catálogo
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-inv');
  delete from public.user_roles where user_id = v_miembro and role in ('prueba-rls-prod-ver', 'prueba-rls-prod-edit');
  begin
    insert into public.modulos_instalacion (slug, activo) values ('inventario', true)
    on conflict (slug) do update set activo = true;
    v := 'activó';
  exception when others then v := sqlstate;
  end;
  perform set_config('request.jwt.claims', v_jm, true);
  if v <> 'activó' then
    r := r || E'\nOMITIDO 19.15 lector desde inventario · no se pudo activar inventario en la transacción: ' || v
           || E'\nOMITIDO 19.23 línea desde inventario · no se pudo activar inventario en la transacción: ' || v;
  elsif public.puede_ver_app('productos') then
    r := r || E'\nOMITIDO 19.15 lector desde inventario · la cuenta miembro ya ve Productos por un rol de la instalación'
           || E'\nOMITIDO 19.23 línea desde inventario · la cuenta miembro ya ve Productos por un rol de la instalación';
  else
    set local role authenticated;
    begin
      select count(*) into v_n from public.productos where id = v_p9;
      select count(*) into v_m from public.productos_cambios;
      v := case when v_n = 1 then 'lee' else 'no lee' end || ' / ' || v_m || ' filas';
    exception when others then v := sqlstate;
    end;
    begin
      insert into public.prueba_rls_lineas (producto_id, cantidad) values (v_p9, 3) returning id into v_linea;
      w := 'entró';
    exception when others then w := sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = 'lee / 0 filas' then 'OK      ' else 'FALLA   ' end || '19.15 miembro con solo app_inventario lee productos y productos_cambios → lee / 0 filas · ' || v;
    perform set_config('request.jwt.claims', '', true);
    select count(*) into v_n from public.prueba_rls_lineas l
     where l.id = v_linea and w = 'entró' and l.unidad = 'und' and l.factor = 1 and l.cantidad_base = 3
       and l.producto_codigo = 'PRUEBA-RLS-9' and l.impuesto = (select p.impuesto from public.productos p where p.id = v_p9);
    r := r || E'\n' || case when w = 'entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '19.23 miembro con solo app_inventario crea una línea con unidad nula → entró / 1 en la unidad base con copias · ' || w || ' / ' || v_n;
  end if;
  perform set_config('request.jwt.claims', '', true);
  delete from public.user_roles where user_id = v_miembro and role = 'prueba-rls-prod-inv';
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-edit');

  -- 19.16 Módulo inactivo: ni lee ni escribe
  update public.modulos_instalacion set activo = false where slug = 'productos';
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    select count(*) into v_n from public.productos;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-16', 'Prueba RLS inactivo');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.modulos_instalacion set activo = true where slug = 'productos';
  r := r || E'\n' || case when v = '0 filas / 42501' then 'OK      ' else 'FALLA   ' end || '19.16 módulo inactivo: lee y escribe → 0 filas / 42501 · ' || v;

  -- 19.17 Importación simulada: una nueva sin código, una existente con otro
  -- nombre y una con una unidad que no existe; nada queda y la serie no avanza
  v_filas := jsonb_build_array(
    jsonb_build_object('fila', 1, 'nombre', 'Prueba RLS importada',
                       'conversiones', jsonb_build_array(jsonb_build_object('unidad', 'prueba_rls_caja', 'factor', '6'))),
    jsonb_build_object('fila', 2, 'codigo', 'prueba-rls-5', 'nombre', 'Prueba RLS precio renombrado'),
    jsonb_build_object('fila', 3, 'codigo', 'PRUEBA-RLS-IMP3', 'nombre', 'Prueba RLS sin unidad', 'unidad_base', 'prueba_rls_no_existe'));
  select last_value || '/' || is_called into v_serie from public.serie_producto;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    v_j := public.productos_importar(v_filas, true);
    v := (v_j ->> 'crear') || ' / ' || (v_j ->> 'actualizar') || ' / ' || (v_j ->> 'error');
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.productos p
   where p.nombre in ('Prueba RLS importada', 'Prueba RLS precio renombrado', 'Prueba RLS sin unidad');
  select v || ' / ' || v_n || ' escritas / ' || case when last_value || '/' || is_called = v_serie then 'serie igual' else 'serie avanzó' end
    into v from public.serie_producto;
  r := r || E'\n' || case when v = '1 / 1 / 1 / 0 escritas / serie igual' then 'OK      ' else 'FALLA   ' end || '19.17 importación simulada: nueva, existente y con error → 1 / 1 / 1 / 0 escritas / serie igual · ' || v;

  -- 19.18 La misma importación sin simular; reimportar las válidas idénticas
  -- (con el código que recibió la nueva y sus conversiones) no cambia nada
  select count(*) into v_m from public.audit_log a where a.user_id = v_miembro and a.action = 'productos.importar';
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    v_j := public.productos_importar(v_filas, false);
    v := 'crear ' || (v_j ->> 'crear') || ' / actualizar ' || (v_j ->> 'actualizar') || ' / error ' || (v_j ->> 'error');
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_cod := v_j -> 'filas' -> 0 ->> 'codigo';
  select count(*) into v_n from public.productos p
   where p.codigo = v_cod and p.nombre = 'Prueba RLS importada' and p.creado_via = 'importacion'
     and exists (select 1 from public.productos_conversiones k where k.producto_id = p.id and k.unidad = 'prueba_rls_caja' and k.factor = 6);
  select count(*) - v_m into v_m from public.audit_log a where a.user_id = v_miembro and a.action = 'productos.importar';
  v := v || ' / importacion ' || v_n || ' / auditoría ' || v_m;
  select count(*) into v_k from public.productos_cambios c
   where c.entidad_id in (v_p5::text, (select p.id::text from public.productos p where p.codigo = v_cod));
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    v_j := public.productos_importar(jsonb_build_array(
      jsonb_build_object('fila', 1, 'codigo', v_cod, 'nombre', 'Prueba RLS importada',
                         'conversiones', jsonb_build_array(jsonb_build_object('unidad', 'prueba_rls_caja', 'factor', 6))),
      jsonb_build_object('fila', 2, 'codigo', 'prueba-rls-5', 'nombre', 'Prueba RLS precio renombrado')), false);
    v := v || ' / sin_cambio ' || (v_j ->> 'sin_cambio');
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) - v_k into v_k from public.productos_cambios c
   where c.entidad_id in (v_p5::text, (select p.id::text from public.productos p where p.codigo = v_cod));
  v := v || ' / historial ' || v_k;
  r := r || E'\n' || case when v = 'crear 1 / actualizar 1 / error 1 / importacion 1 / auditoría 1 / sin_cambio 2 / historial 0' then 'OK      ' else 'FALLA   ' end || '19.18 importación real y reimportación idéntica → crear 1 / actualizar 1 / error 1 / importacion 1 / auditoría 1 / sin_cambio 2 / historial 0 · ' || v;

  -- 19.19 Repetidos en el lote: el mismo código, dos que normalizan igual y
  -- dos sin código con el mismo nombre; todas con error y nada escrito
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    v_j := public.productos_importar(jsonb_build_array(
      jsonb_build_object('fila', 1, 'codigo', 'PRUEBA-RLS-R1', 'nombre', 'Prueba RLS r1'),
      jsonb_build_object('fila', 2, 'codigo', 'prueba-rls-r1', 'nombre', 'Prueba RLS r1 bis'),
      jsonb_build_object('fila', 3, 'codigo', 'PRUEBA-RLS R2', 'nombre', 'Prueba RLS r2'),
      jsonb_build_object('fila', 4, 'codigo', 'PRUEBA-RLSR2', 'nombre', 'Prueba RLS r2 bis'),
      jsonb_build_object('fila', 5, 'nombre', 'Prueba RLS repetido'),
      jsonb_build_object('fila', 6, 'nombre', ' prueba rls  repetido ')), false);
    v := 'error ' || (v_j ->> 'error') || ' / crear ' || (v_j ->> 'crear');
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.productos p
   where p.codigo in ('PRUEBA-RLS-R1', 'PRUEBA-RLSR2') or lower(p.nombre) like 'prueba rls r_' or lower(p.nombre) like '%repetido%';
  v := v || ' / ' || v_n || ' escritas';
  r := r || E'\n' || case when v = 'error 6 / crear 0 / 0 escritas' then 'OK      ' else 'FALLA   ' end || '19.19 lote con códigos repetidos, normalizados iguales y nombres repetidos → error 6 / crear 0 / 0 escritas · ' || v;

  -- 19.20 Importar sin edit_productos; un lote de 501 filas
  delete from public.user_roles where user_id = v_miembro and role = 'prueba-rls-prod-edit';
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-ver');
  perform set_config('request.jwt.claims', v_jm, true);
  if public.has_perm('edit_productos') then
    v := 'omitido';
  else
    set local role authenticated;
    begin
      perform public.productos_importar('[]'::jsonb, true);
      v := 'importó';
    exception when others then v := sqlstate;
    end;
    reset role;
  end if;
  perform set_config('request.jwt.claims', '', true);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-edit');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    perform public.productos_importar((select jsonb_agg(jsonb_build_object('fila', g, 'nombre', 'Prueba RLS tope ' || g)) from generate_series(1, 501) g), true);
    v := v || ' / importó';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  if v like 'omitido%' then
    r := r || E'\nOMITIDO 19.20 importar sin edit_productos · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    r := r || E'\n' || case when v = '42501 / 22023' then 'OK      ' else 'FALLA   ' end || '19.20 importar sin edit_productos y 501 filas → 42501 / 22023 · ' || v;
  end if;

  -- 19.21 Lote de 500 filas nuevas con conversión, simulado como el miembro:
  -- tiene que caber holgado en el statement_timeout del rol authenticated
  perform set_config('request.jwt.claims', '', true);
  select coalesce((select substr(c, char_length('statement_timeout=') + 1)
                     from pg_catalog.pg_roles x, unnest(x.rolconfig) c
                    where x.rolname = 'authenticated' and c like 'statement_timeout=%'), 'sin tope')
    into v_tope;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  v_t0 := clock_timestamp();
  begin
    v_j := public.productos_importar((select jsonb_agg(jsonb_build_object(
             'fila', g, 'codigo', 'PRUEBA-RLS-L' || g, 'nombre', 'Prueba RLS lote ' || g, 'precio_lista', '1000.5',
             'conversiones', jsonb_build_array(jsonb_build_object('unidad', 'prueba_rls_caja', 'factor', '12'))))
             from generate_series(1, 500) g), true);
    v := 'terminó ' || (v_j ->> 'crear');
  exception when others then v := sqlstate;
  end;
  v_ms := (extract(epoch from clock_timestamp() - v_t0) * 1000)::int;
  reset role;
  r := r || E'\n' || case when v = 'terminó 500' and v_ms < 6000 then 'OK      ' else 'FALLA   ' end || '19.21 lote de 500 filas simulado en menos de 6 s → terminó 500 · ' || v || ' en ' || v_ms || ' ms (statement_timeout de authenticated: ' || v_tope || ')';

  -- 19.22 Anónimo: sin lectura ni EXECUTE en las funciones del módulo
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    select count(*) into v_n from public.productos;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  v := v || ' / ' || case when has_function_privilege('anon', 'public.productos_buscar(text,uuid,boolean,text,text,boolean,integer,integer)', 'execute')
                            or has_function_privilege('anon', 'public.productos_importar(jsonb,boolean)', 'execute')
                            or has_function_privilege('anon', 'public.productos_factor(uuid,text)', 'execute')
                            or has_function_privilege('anon', 'public.productos_impuesto_predeterminar(text)', 'execute')
                          then 'ejecuta' else 'no ejecuta' end;
  r := r || E'\n' || case when v = '42501 / no ejecuta' then 'OK      ' else 'FALLA   ' end || '19.22 anon lee productos y ejecuta buscar, importar, factor y predeterminar → 42501 / no ejecuta · ' || v;

  -- 19.24 Sin app_productos ni un módulo dependiente, con el módulo activo y
  -- filas en las cinco tablas: no lee nada del catálogo
  perform set_config('request.jwt.claims', '', true);
  delete from public.user_roles where user_id = v_miembro and role like 'prueba-rls-prod-%';
  select (exists (select 1 from public.productos))::int + (exists (select 1 from public.productos_categorias))::int
       + (exists (select 1 from public.productos_unidades))::int + (exists (select 1 from public.productos_conversiones))::int
       + (exists (select 1 from public.productos_impuestos))::int into v_k;
  perform set_config('request.jwt.claims', v_jm, true);
  if public.productos_puede_leer() then
    r := r || E'\nOMITIDO 19.24 miembro sin lectura · la cuenta miembro ya lee el catálogo por un rol de la instalación';
  else
    set local role authenticated;
    begin
      select (select count(*) from public.productos) || ' / ' || (select count(*) from public.productos_categorias) || ' / '
          || (select count(*) from public.productos_unidades) || ' / ' || (select count(*) from public.productos_conversiones) || ' / '
          || (select count(*) from public.productos_impuestos) into v;
    exception when others then v := sqlstate;
    end;
    reset role;
    r := r || E'\n' || case when v = '0 / 0 / 0 / 0 / 0' and v_k = 5 then 'OK      ' else 'FALLA   ' end || '19.24 miembro sin lectura lee productos, categorías, unidades, conversiones y clases → 0 ×5 · ' || v || ' (tablas con filas: ' || v_k || ')';
  end if;

  -- 19.25 Con solo app_productos: no cambia ni borra productos, categorías,
  -- unidades ni conversiones, y no pone una conversión
  perform set_config('request.jwt.claims', '', true);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-ver');
  perform set_config('request.jwt.claims', v_jm, true);
  if public.has_perm('edit_productos') then
    r := r || E'\nOMITIDO 19.25 miembro sin edit_productos · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    set local role authenticated;
    v := '';
    foreach w in array array[
      format('update public.productos set nombre = nombre where id = %L', v_p5),
      format('delete from public.productos where id = %L', v_p8b),
      format('update public.productos_categorias set nombre = nombre where id = %L', v_cat_a),
      format('delete from public.productos_categorias where id = %L', v_cat_b),
      'update public.productos_unidades set nombre = nombre where clave = ''prueba_rls_fina''',
      'delete from public.productos_unidades where clave = ''prueba_rls_otra''',
      format('update public.productos_conversiones set factor = factor where producto_id = %L', v_p7),
      format('delete from public.productos_conversiones where producto_id = %L', v_p9)] loop
      begin
        execute w;
        get diagnostics v_n = row_count;
        v := v || v_n || ' / ';
      exception when others then v := v || sqlstate || ' / ';
      end;
    end loop;
    begin
      insert into public.productos_conversiones (producto_id, unidad, factor) values (v_p8b, 'prueba_rls_fina', 2);
      v := v || 'entró';
    exception when others then v := v || case when sqlstate in ('42501', '23503') then 'rechazó' else sqlstate end;
    end;
    reset role;
    r := r || E'\n' || case when v = '0 / 0 / 0 / 0 / 0 / 0 / 0 / 0 / rechazó' then 'OK      ' else 'FALLA   ' end || '19.25 miembro con solo app_productos cambia y borra productos, categorías, unidades y conversiones, y pone una conversión → 0 ×8 / rechazó · ' || v;
  end if;

  -- 19.26 Con edit_productos: no cambia ni borra una clase de impuesto
  perform set_config('request.jwt.claims', '', true);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-edit');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.productos_impuestos set nombre = nombre where clave = 'prueba_rls_iva';
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  begin
    delete from public.productos_impuestos where clave = 'iva_exento';
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '0 filas / 0 filas' then 'OK      ' else 'FALLA   ' end || '19.26 miembro con edit_productos cambia y borra una clase de impuesto → 0 filas / 0 filas · ' || v;

  -- 19.27 Con solo edit_productos, sin lectura: no escribe a ciegas (una
  -- categoría bajo una de nivel 3 o bajo una archivada, un producto) ni
  -- importa
  perform set_config('request.jwt.claims', '', true);
  delete from public.user_roles where user_id = v_miembro and role like 'prueba-rls-prod-%';
  insert into public.roles (name, permissions) values ('prueba-rls-prod-solo-edit', array['edit_productos']);
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-solo-edit');
  insert into public.productos_categorias (nombre, archivado_en) values ('Prueba RLS archivada', now()) returning id into v_cat_arch;
  perform set_config('request.jwt.claims', v_jm, true);
  if public.productos_puede_leer() then
    r := r || E'\nOMITIDO 19.27 miembro con solo edit_productos · la cuenta miembro ya lee el catálogo por un rol de la instalación';
  else
    set local role authenticated;
    begin
      insert into public.productos_categorias (nombre, padre_id) values ('Prueba RLS nivel 4', v_cat_x2);
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    begin
      insert into public.productos_categorias (nombre, padre_id) values ('Prueba RLS bajo archivada', v_cat_arch);
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-27', 'Prueba RLS a ciegas');
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      perform public.productos_importar('[]'::jsonb, true);
      v := v || ' / importó';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) into v_n from public.productos_categorias c where c.nombre in ('Prueba RLS nivel 4', 'Prueba RLS bajo archivada');
    v := v || ' / ' || v_n || ' escritas';
    r := r || E'\n' || case when v = '42501 / 42501 / 42501 / 42501 / 0 escritas' then 'OK      ' else 'FALLA   ' end || '19.27 miembro con solo edit_productos crea categorías bajo el nivel 3 y bajo una archivada, un producto e importa → 42501 ×4 / 0 escritas · ' || v;
  end if;

  -- 19.28 Un alta rechazada no gasta un número de la serie: sin
  -- edit_productos y con el módulo inactivo
  perform set_config('request.jwt.claims', '', true);
  delete from public.user_roles where user_id = v_miembro and role like 'prueba-rls-prod-%';
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-ver');
  select last_value || '/' || is_called into v_serie from public.serie_producto;
  perform set_config('request.jwt.claims', v_jm, true);
  if public.has_perm('edit_productos') then
    r := r || E'\nOMITIDO 19.28 alta rechazada y serie · la cuenta miembro ya tiene edit_productos por un rol de la instalación';
  else
    set local role authenticated;
    begin
      insert into public.productos (nombre) values ('Prueba RLS sin permiso');
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-edit');
    update public.modulos_instalacion set activo = false where slug = 'productos';
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      insert into public.productos (nombre) values ('Prueba RLS inactivo sin código');
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    update public.modulos_instalacion set activo = true where slug = 'productos';
    select v || ' / ' || case when last_value || '/' || is_called = v_serie then 'serie igual' else 'serie avanzó' end
      into v from public.serie_producto;
    r := r || E'\n' || case when v = '42501 / 42501 / serie igual' then 'OK      ' else 'FALLA   ' end || '19.28 alta sin código sin edit_productos y con el módulo inactivo → 42501 / 42501 / serie igual · ' || v;
  end if;
  perform set_config('request.jwt.claims', '', true);
  delete from public.user_roles where user_id = v_miembro and role like 'prueba-rls-prod-%';
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-prod-edit');

  -- 19.29 El código no cambia en un producto archivado ni en uno con líneas
  -- (no queda libre para otro); en uno libre sí, y uno igual tras normalizar
  -- no es un cambio
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.productos (codigo, nombre, archivado_en) values ('PRUEBA-RLS-ARCH', 'Prueba RLS archivado', now()) returning id into v_arch;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-LIBRE', 'Prueba RLS libre de líneas') returning id into v_libre;
  v := '';
  foreach w in array array[v_arch::text, v_p8a::text] loop
    begin
      update public.productos set codigo = 'PRUEBA-RLS-OTRO' where id = w::uuid;
      v := v || 'cambió / ';
    exception when others then get stacked diagnostics v_cod = pg_exception_hint; v := v || sqlstate || ' ' || v_cod || ' / ';
    end;
  end loop;
  begin
    update public.productos set codigo = ' prueba-rls-arch ', nombre = 'Prueba RLS archivado 2' where id = v_arch;
    get diagnostics v_n = row_count;
    v := v || v_n || ' filas';
  exception when others then v := v || sqlstate;
  end;
  begin
    update public.productos set codigo = 'prueba-rls-libre 2' where id = v_libre;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-ARCH', 'Prueba RLS reuso');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.productos p where p.id = v_libre and p.codigo = 'PRUEBA-RLS-LIBRE2';
  v := v || ' / ' || v_n;
  r := r || E'\n' || case when v = '23514 productos_codigo_archivado / 23514 productos_codigo_en_uso / 1 filas / 1 filas / 23505 / 1' then 'OK      ' else 'FALLA   ' end || '19.29 cambiar el código de un archivado, de uno con líneas, igual tras normalizar y de uno libre; reusar el archivado → 23514 archivado / 23514 en_uso / 1 filas / 1 filas / 23505 / 1 · ' || v;

  -- 19.30 Una línea que cambia de producto toma la unidad base, la clase y
  -- el porcentaje del producto nuevo
  insert into public.productos (codigo, nombre, unidad_base, impuesto)
  values ('PRUEBA-RLS-30', 'Prueba RLS otro producto', 'prueba_rls_fina', 'prueba_rls_iva') returning id into v_pb;
  insert into public.prueba_rls_lineas (producto_id, cantidad) values (v_p5, 1) returning id into v_linea;
  begin
    update public.prueba_rls_lineas set producto_id = v_pb where id = v_linea;
    v := 'cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := sqlstate || ' ' || w;
  end;
  select count(*) into v_n from public.prueba_rls_lineas l
   where l.id = v_linea and l.producto_codigo = 'PRUEBA-RLS-30' and l.unidad = 'prueba_rls_fina' and l.factor = 1
     and l.impuesto = 'prueba_rls_iva' and l.porcentaje_impuesto = 7;
  r := r || E'\n' || case when v = 'cambió' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '19.30 línea que cambia a un producto con otra unidad base y otra clase → cambió / 1 con las del producto nuevo · ' || v || ' / ' || v_n;

  -- 19.31 Una tabla de líneas registrada y luego borrada no bloquea el cambio
  -- de unidad base de un producto libre
  create table public.prueba_rls_lineas_borrada (id uuid primary key default gen_random_uuid());
  perform public.productos_aplicar_linea('public.prueba_rls_lineas_borrada', 'inventario', false);
  drop table public.prueba_rls_lineas_borrada;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.productos set unidad_base = 'prueba_rls_fina' where id = v_libre;
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = '1 filas' then 'OK      ' else 'FALLA   ' end || '19.31 cambiar la unidad base con una tabla de líneas registrada y borrada → 1 filas · ' || v;

  -- 19.32 Un producto cuya unidad base y clase se archivaron sigue entrando
  -- en líneas nuevas con ellas; otra unidad archivada no
  insert into public.productos_unidades (clave, nombre) values ('prueba_rls_arch', 'Prueba RLS archivable');
  insert into public.productos_impuestos (clave, nombre, tipo, tratamiento, porcentaje) values ('prueba_rls_arch', 'Prueba RLS clase archivable', 'iva', 'gravado', 3);
  insert into public.productos (codigo, nombre, unidad_base, impuesto)
  values ('PRUEBA-RLS-32', 'Prueba RLS base archivada', 'prueba_rls_arch', 'prueba_rls_arch') returning id into v_pc;
  update public.productos_unidades set archivado_en = now() where clave = 'prueba_rls_arch';
  update public.productos_impuestos set archivado_en = now() where clave = 'prueba_rls_arch';
  begin
    insert into public.prueba_rls_lineas (producto_id, cantidad) values (v_pc, 2) returning id into v_linea;
    v := 'entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := sqlstate || ' ' || w;
  end;
  select count(*) into v_n from public.prueba_rls_lineas l
   where l.id = v_linea and l.producto_id = v_pc and l.unidad = 'prueba_rls_arch' and l.factor = 1
     and l.impuesto = 'prueba_rls_arch' and l.porcentaje_impuesto = 3;
  begin
    insert into public.prueba_rls_lineas (producto_id, unidad, cantidad) values (v_p9, 'prueba_rls_arch', 1);
    v := v || ' / ' || v_n || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || v_n || ' / ' || sqlstate || ' ' || w;
  end;
  r := r || E'\n' || case when v = 'entró / 1 / 23514 productos_unidad_archivada' then 'OK      ' else 'FALLA   ' end || '19.32 línea de un producto con su unidad base y su clase archivadas; otra unidad archivada → entró / 1 / 23514 productos_unidad_archivada · ' || v;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 20) Freno de la auditoría: tope de la sesión y exención de la base ============
-- 02b-auditoria-freno.sql, con 02e-auditoria-pila.sql para el caso 20.9.
-- El miembro llena su tope de 300 filas; con el tope lleno, un insert
-- directo sigue rechazado aunque diga ser una acción exenta, como una
-- función no exenta que cite la firma de una exenta en un comentario de su
-- sentencia, y las tres funciones de la base siguen escribiendo la suya. El
-- contador se pone a cero antes y now() no avanza dentro de la transacción:
-- toda la sección cae en la misma hora.
do $$
declare
  r text := '';
  v text;
  w text;
  v_a text;
  v_n int;
  v_m int;
  v_id uuid;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_jm text;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regprocedure('public.audit_log_freno()') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 20    freno de la auditoría · falta 02b-auditoria-freno.sql', true);
    return;
  end if;
  if v_miembro is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 20    freno de la auditoría · falta la cuenta miembro', true);
    return;
  end if;

  perform set_config('request.jwt.claims', '', true);
  delete from public.api_rate_limits where clave = 'audit:' || v_miembro::text;
  v_jm := json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text;

  -- 20.1 Entran 300 y la 301 se rechaza
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    for i in 1..300 loop
      insert into public.audit_log (user_id, action, created_at) values (v_miembro, 'prueba.freno', '2000-01-01');
    end loop;
    v := 'entraron';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.audit_log (user_id, action) values (v_miembro, 'prueba.freno');
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || sqlstate || ' ' || w;
  end;
  reset role;
  r := r || E'\n' || case when v = 'entraron / 42501 auditoria_limite' then 'OK      ' else 'FALLA   ' end || '20.1  miembro inserta 300 filas y la 301 → entraron / 42501 auditoria_limite · ' || v;

  -- 20.2 created_at lo pone el servidor, no el 2000-01-01 que mandó
  select count(*) filter (where created_at = now()), count(*) into v_n, v_m
    from public.audit_log where user_id = v_miembro and action = 'prueba.freno';
  r := r || E'\n' || case when v_n = 300 and v_m = 300 then 'OK      ' else 'FALLA   ' end || '20.2  las 300 filas llevan el created_at del servidor → 300 de 300 · ' || v_n || ' de ' || v_m;

  -- 20.3 La acción sola no exime: el cliente no puede hacerse pasar por la base
  v := '';
  set local role authenticated;
  foreach v_a in array array['estados.transicion', 'crm.exportar', 'productos.importar'] loop
    begin
      insert into public.audit_log (user_id, action) values (v_miembro, v_a);
      v := v || ' entró';
    exception when others then v := v || ' ' || sqlstate;
    end;
  end loop;
  reset role;
  r := r || E'\n' || case when v = ' 42501 42501 42501' then 'OK      ' else 'FALLA   ' end || '20.3  insert directo con una acción exenta y el tope lleno → 42501 42501 42501 ·' || v;

  -- 20.4 La service role no tiene tope
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  begin
    set local role service_role;
    insert into public.audit_log (user_id, action, origen) values (v_miembro, 'prueba.freno_servidor', 'servidor');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = 'entró' then 'OK      ' else 'FALLA   ' end || '20.4  la service role escribe con el tope del miembro lleno → entró · ' || v;

  -- 20.5 400 transiciones seguidas, con el tope lleno
  if to_regprocedure('public.aplicar_transicion(text,uuid,text,text)') is null then
    r := r || E'\nOMITIDO 20.5  transiciones exentas · falta 09c-estados.sql';
  else
    create temp table prueba_rls_freno (id uuid primary key default gen_random_uuid(), estado text not null default 'borrador');
    grant select, insert, update on prueba_rls_freno to authenticated;
    perform public.estados_registrar('prueba_rls_freno', 'prueba_rls_freno'::regclass);
    insert into public.estados (entidad, clave, nombre, categoria, inicial, orden) values
      ('prueba_rls_freno', 'borrador', 'Borrador', 'borrador', true, 1),
      ('prueba_rls_freno', 'aprobado', 'Aprobado', 'aprobado', false, 2);
    insert into public.estados_transiciones (entidad, desde, hacia, permiso) values
      ('prueba_rls_freno', 'borrador', 'aprobado', 'prueba_rls_freno'),
      ('prueba_rls_freno', 'aprobado', 'borrador', 'prueba_rls_freno');
    insert into public.roles (name, permissions) values ('prueba-rls-freno', array['prueba_rls_freno']);
    insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-freno');

    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      insert into prueba_rls_freno (estado) values ('borrador') returning id into v_id;
      for i in 1..200 loop
        perform public.aplicar_transicion('prueba_rls_freno', v_id, 'borrador', 'aprobado');
        perform public.aplicar_transicion('prueba_rls_freno', v_id, 'aprobado', 'borrador');
      end loop;
      v := 'aplicó';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := sqlstate || ' ' || w;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) into v_n from public.audit_log where action = 'estados.transicion' and entity = 'prueba_rls_freno';
    r := r || E'\n' || case when v = 'aplicó' and v_n = 400 then 'OK      ' else 'FALLA   ' end || '20.5  400 transiciones con el tope lleno → aplicó / 400 en auditoría · ' || v || ' / ' || v_n;
  end if;

  -- 20.6 400 exportaciones seguidas (sin cuentas: un responsable que no existe)
  if to_regprocedure('public.crm_exportar(text,text,text,text,uuid,text,boolean)') is null then
    r := r || E'\nOMITIDO 20.6  exportaciones exentas · falta 21c-crm-exportar.sql';
  else
    insert into public.modulos_instalacion (slug, activo) values ('crm', true)
    on conflict (slug) do update set activo = true;
    insert into public.roles (name, permissions) values ('prueba-rls-freno-crm', array['app_crm', 'exportar_crm']);
    insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-freno-crm');
    select count(*) into v_m from public.audit_log where user_id = v_miembro and action = 'crm.exportar';

    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      for i in 1..400 loop
        perform public.crm_exportar(p_responsable => gen_random_uuid());
      end loop;
      v := 'exportó';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := sqlstate || ' ' || w;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) - v_m into v_n from public.audit_log where user_id = v_miembro and action = 'crm.exportar';
    r := r || E'\n' || case when v = 'exportó' and v_n = 400 then 'OK      ' else 'FALLA   ' end || '20.6  400 exportaciones del crm con el tope lleno → exportó / 400 en auditoría · ' || v || ' / ' || v_n;
  end if;

  -- 20.7 400 importaciones seguidas (lotes vacíos: cada uno deja su fila)
  if to_regprocedure('public.productos_importar(jsonb,boolean)') is null then
    r := r || E'\nOMITIDO 20.7  importaciones exentas · falta 22-catalogo.sql';
  else
    insert into public.modulos_instalacion (slug, activo) values ('productos', true)
    on conflict (slug) do update set activo = true;
    insert into public.roles (name, permissions) values ('prueba-rls-freno-prod', array['app_productos', 'edit_productos']);
    insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-freno-prod');
    select count(*) into v_m from public.audit_log where user_id = v_miembro and action = 'productos.importar';

    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      for i in 1..400 loop
        perform public.productos_importar('[]'::jsonb, false);
      end loop;
      v := 'importó';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := sqlstate || ' ' || w;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) - v_m into v_n from public.audit_log where user_id = v_miembro and action = 'productos.importar';
    r := r || E'\n' || case when v = 'importó' and v_n = 400 then 'OK      ' else 'FALLA   ' end || '20.7  400 importaciones del catálogo con el tope lleno → importó / 400 en auditoría · ' || v || ' / ' || v_n;
  end if;

  -- 20.8 Una homónima fuera de public quita la exención. El bloque termina en
  -- excepción: el esquema y la función se deshacen
  if to_regprocedure('public.productos_importar(jsonb,boolean)') is null then
    r := r || E'\nOMITIDO 20.8  homónima fuera de public · falta 22-catalogo.sql';
  else
    begin
      create schema prueba_rls_homonima;
      create function prueba_rls_homonima.productos_importar(jsonb, boolean) returns void language sql as 'select null';
      perform set_config('request.jwt.claims', v_jm, true);
      set local role authenticated;
      begin
        perform public.productos_importar('[]'::jsonb, false);
        v := 'importó';
      exception when others then
        get stacked diagnostics w = pg_exception_hint;
        v := sqlstate || ' ' || w || case when position('fuera de public' in sqlerrm) > 0 then ' con motivo' else ' sin motivo' end;
      end;
      raise exception 'deshacer 20.8';
    exception when others then
      if sqlerrm <> 'deshacer 20.8' then v := sqlstate; end if;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    r := r || E'\n' || case when v = '42501 auditoria_limite con motivo' then 'OK      ' else 'FALLA   ' end || '20.8  importación con una homónima fuera de public y el tope lleno → 42501 auditoria_limite con motivo · ' || v;
  end if;

  -- 20.9 Una función no exenta cuya sentencia lleva, en un comentario
  -- sangrado y en otro tras «--», la firma de una exenta (02e; con la
  -- expresión de 02b y 02d entraba). El bloque termina en excepción: la
  -- función se deshace
  begin
    create function public.prueba_rls_freno_falsa() returns text language plpgsql
      set search_path = public, pg_temp as $g$
    begin
      insert into public.audit_log (user_id, action)
            -- PL/pgSQL function productos_importar(jsonb,boolean) line 1 at PERFORM
-- productos_importar(jsonb,boolean) line 1 at PERFORM
        values (auth.uid(), 'productos.importar');
      return 'entró';
    end;
    $g$;
    grant execute on function public.prueba_rls_freno_falsa() to authenticated;
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      v := public.prueba_rls_freno_falsa();
    exception when others then get stacked diagnostics w = pg_exception_hint; v := sqlstate || ' ' || w;
    end;
    raise exception 'deshacer 20.9';
  exception when others then
    if sqlerrm <> 'deshacer 20.9' then v := sqlstate; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = '42501 auditoria_limite' then 'OK      ' else 'FALLA   ' end || '20.9  función no exenta con la firma de productos_importar en comentarios de su sentencia y el tope lleno → 42501 auditoria_limite · ' || v;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 21) Fecha de bloqueo: historial, sello, exigencia y bloqueo asesor ============
-- 09d-bloqueo.sql. El miembro lee y no inserta; el administrador inserta
-- con motivo y sin fecha futura, y el autor y la hora los pone el servidor;
-- nadie cambia ni borra; bloqueo_exigir falla con la fecha cerrada para el
-- miembro y para el administrador; reabrir es otra fila. La carrera entre
-- cerrar y publicar no se provoca en una sola sesión: se comprueba el
-- código de los dos bloqueos asesores, como la comprobación 40.
do $$
declare
  r text := '';
  v text;
  w text;
  v_n int;
  v_hoy date;
  v_cierre date;
  v_quien text;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_jm text;
  v_ja text;
  v_otro uuid := gen_random_uuid();
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.bloqueos') is null or to_regprocedure('public.bloqueo_exigir(date,text)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 21    fecha de bloqueo · falta 09d-bloqueo.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 21    fecha de bloqueo · faltan las cuentas miembro o admin', true);
    return;
  end if;
  v_jm := json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text;
  v_ja := json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text;
  perform set_config('request.jwt.claims', '', true);
  v_hoy := (now() at time zone public.zona_instalacion())::date;
  v_cierre := v_hoy - 30;

  -- 21.1 El miembro lee y no inserta
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    select count(*) into v_n from public.bloqueos;
    v := 'lee';
  exception when others then v := sqlstate;
  end;
  begin
    insert into public.bloqueos (fecha, motivo) values (v_cierre, 'Prueba RLS miembro');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = 'lee / 42501' then 'OK      ' else 'FALLA   ' end || '21.1  miembro lee bloqueos e inserta una fila → lee / 42501 · ' || v;

  -- 21.2 El administrador: motivo de dos letras, fecha de mañana, ámbito
  -- impuestos y una válida con autor y hora falsos (los pone el servidor)
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  v := '';
  begin
    insert into public.bloqueos (fecha, motivo) values (v_cierre, 'ab');
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    insert into public.bloqueos (fecha, motivo) values (v_hoy + 1, 'Prueba RLS mañana');
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    insert into public.bloqueos (ambito, fecha, motivo) values ('impuestos', v_cierre, 'Prueba RLS impuestos');
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    insert into public.bloqueos (fecha, motivo, autor_id, created_at) values (v_cierre, 'Prueba RLS cierre', v_otro, '2000-01-01');
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v := substr(v, 4);
  select count(*) into v_n from public.bloqueos b
   where b.motivo = 'Prueba RLS cierre' and b.fecha = v_cierre and b.autor_id = v_admin and b.created_at >= now();
  r := r || E'\n' || case when v = '23514 / 23514 bloqueo_futuro / 23514 / entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '21.2  admin con motivo corto, fecha futura, ámbito impuestos y autor falso → 23514 / 23514 bloqueo_futuro / 23514 / entró con su autor y hora · ' || v || ' / ' || v_n;

  -- 21.3 Nadie de la API cambia ni borra, tampoco el administrador
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    update public.bloqueos set motivo = 'Prueba RLS cambiado' where motivo = 'Prueba RLS cierre';
    v := 'cambió';
  exception when others then v := sqlstate;
  end;
  begin
    delete from public.bloqueos where motivo = 'Prueba RLS cierre';
    v := v || ' / borró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  r := r || E'\n' || case when v = '42501 / 42501' then 'OK      ' else 'FALLA   ' end || '21.3  admin cambia y borra la fila → 42501 / 42501 · ' || v;

  -- 21.4 bloqueo_exigir con la fecha cerrada, el día siguiente y nulo, igual
  -- para el miembro y el administrador; un ámbito desconocido
  v := '';
  foreach v_quien in array array[v_jm, v_ja] loop
    perform set_config('request.jwt.claims', v_quien, true);
    set local role authenticated;
    begin
      perform public.bloqueo_exigir(v_cierre);
      w := 'pasa';
    exception when others then get stacked diagnostics w = pg_exception_hint; w := rtrim(sqlstate || ' ' || w);
    end;
    v := v || ' | ' || w;
    begin
      perform public.bloqueo_exigir(v_cierre + 1);
      w := 'pasa';
    exception when others then get stacked diagnostics w = pg_exception_hint; w := rtrim(sqlstate || ' ' || w);
    end;
    v := v || ' / ' || w;
    begin
      perform public.bloqueo_exigir(null);
      w := 'pasa';
    exception when others then get stacked diagnostics w = pg_exception_hint; w := rtrim(sqlstate || ' ' || w);
    end;
    v := v || ' / ' || w;
    reset role;
  end loop;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    perform public.bloqueo_exigir(v_cierre + 1, 'impuestos');
    w := 'pasa';
  exception when others then get stacked diagnostics w = pg_exception_hint; w := rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v := substr(v || ' | ' || w, 4);
  r := r || E'\n' || case when v = '23514 bloqueo_periodo / pasa / 23514 bloqueo_periodo | 23514 bloqueo_periodo / pasa / 23514 bloqueo_periodo | 22023 bloqueo_ambito' then 'OK      ' else 'FALLA   ' end || '21.4  bloqueo_exigir con la fecha cerrada, el día siguiente y nulo (miembro | admin) y ámbito impuestos → 23514 / pasa / 23514 ×2 | 22023 · ' || v;

  -- 21.5 Reabrir: una fecha anterior es la nueva vigente y la fila vieja queda
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    insert into public.bloqueos (fecha, motivo) values (v_hoy - 60, 'Prueba RLS reabre');
    v := 'entró';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.bloqueos b where b.motivo = 'Prueba RLS cierre';
  v := v || case when public.bloqueo_fecha('global') = v_hoy - 60 then ' / vigente la anterior' else ' / vigente otra' end || ' / ' || v_n;
  r := r || E'\n' || case when v = 'entró / vigente la anterior / 1' then 'OK      ' else 'FALLA   ' end || '21.5  admin reabre con una fecha anterior → entró / vigente la anterior / 1 fila vieja · ' || v;

  -- 21.6 Anónimo: sin lectura ni EXECUTE
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    select count(*) into v_n from public.bloqueos;
    v := 'lee';
  exception when others then v := sqlstate;
  end;
  begin
    perform public.bloqueo_fecha('global');
    v := v || ' / ejecuta';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    perform public.bloqueo_exigir(v_hoy);
    v := v || ' / ejecuta';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = '42501 / 42501 / 42501' then 'OK      ' else 'FALLA   ' end || '21.6  anon lee bloqueos y ejecuta bloqueo_fecha y bloqueo_exigir → 42501 ×3 · ' || v;

  -- 21.7 Los dos bloqueos asesores con la misma llave, en el código
  select case when p.provolatile = 'v' and position('pg_advisory_xact_lock_shared(hashtext(''public.bloqueos''))' in p.prosrc) > 0
              then 'sí' else 'no' end
    into v from pg_catalog.pg_proc p where p.oid = 'public.bloqueo_exigir(date,text)'::regprocedure;
  select v || ' / ' || case when position('pg_advisory_xact_lock(hashtext(''public.bloqueos''))' in p.prosrc) > 0
                             and position('clock_timestamp()' in p.prosrc) > 0 then 'sí' else 'no' end
    into v from pg_catalog.pg_proc p where p.oid = 'public.bloqueos_sellar()'::regprocedure;
  r := r || E'\n' || case when v = 'sí / sí' then 'OK      ' else 'FALLA   ' end || '21.7  bloqueo_exigir volatile con el bloqueo compartido y bloqueos_sellar con el exclusivo y clock_timestamp() → sí / sí · ' || v;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 22) Existencias: permisos, publicación, costo, lotes, conteo y fecha de bloqueo ============
-- 24-inventario.sql con productos e inventario activos en la transacción
-- (se deshace). Roles de prueba prueba-rls-inv-ver (app_inventario), -edit
-- (más edit_inventario), -pub (más publicar_inventario), -cos (más
-- ver_costos) y -prod (edit_productos), que se asignan y quitan a la cuenta
-- miembro como postgres entre casos; productos, bodegas y unidades
-- PRUEBA-RLS. Todo lo que publica o anula va por RPC como la cuenta miembro
-- (set role authenticated con sus claims, en la función temporal
-- prueba_rls_inv_como), nunca como postgres: así se ejercita la cadena de
-- privilegios de la definer. Tras cada caso que publica o anula, las
-- consultas de las comprobaciones 36 y 37 (saldos contra libro y costos
-- contra saldos) tienen que dar 0/0. Los casos corren en el orden en que se
-- apoyan unos en otros; 22.2 y 22.1 van al final, con filas en todo. La
-- cuenta miembro tiene lleno su tope de auditoría (sección 20): cada
-- publicación prueba además que la transición sigue exenta dentro de la
-- definer.
do $$
declare
  r text := '';
  v text;
  w text;
  v_cuadre text;
  v_tabla text;
  v_quien text;
  v_n int;
  v_m int;
  v_k int;
  v_j jsonb;
  v_res jsonb;
  v_x numeric;
  v_y numeric;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_jm text;
  v_ja text;
  v_otro uuid := gen_random_uuid();
  v_hoy date;
  v_moneda text;
  v_real_ver boolean;
  v_real_edit boolean;
  v_real_pub boolean;
  v_real_cos boolean;
  v_prov uuid;
  v_aju uuid;
  v_b1 uuid;
  v_b2 uuid;
  v_b3 uuid;
  v_b4 uuid;
  v_p1 uuid;
  v_pl uuid;
  v_ps uuid;
  v_pv uuid;
  v_p2 uuid;
  v_pn uuid;
  v_p3 uuid;
  v_p4 uuid;
  v_p6 uuid;
  v_p7 uuid;
  v_p8 uuid;
  v_p9 uuid;
  v_pc uuid;
  v_pt uuid;
  v_e1 uuid;
  v_e2 uuid;
  v_s1 uuid;
  v_neg uuid;
  v_sal uuid;
  v_ci uuid;
  v_d uuid;
  v_d2 uuid;
  v_d3 uuid;
  v_l uuid;
  v_lote uuid;
  v_lineas uuid[];
  v_t0 timestamptz;
  v_ms int;
  v_tope text;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.inventario_movimientos') is null or to_regprocedure('public.inventario_publicar(uuid)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 22    existencias · falta 24-inventario.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 22    existencias · faltan las cuentas miembro o admin', true);
    return;
  end if;
  v_jm := json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text;
  v_ja := json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text;

  -- Datos de prueba, como postgres: módulos activos, sin fecha de bloqueo
  -- que estorbe (reabre en 2000-01-01) y sin negativas
  perform set_config('request.jwt.claims', '', true);
  begin
    insert into public.modulos_instalacion (slug, activo) values ('productos', true)
    on conflict (slug) do update set activo = true;
    insert into public.modulos_instalacion (slug, activo) values ('inventario', true)
    on conflict (slug) do update set activo = true;
  exception when others then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 22    existencias · no se pudo activar el módulo en la transacción: ' || sqlstate, true);
    return;
  end;
  v_hoy := (now() at time zone public.zona_instalacion())::date;
  select i.moneda_base into v_moneda from public.instalacion i where i.id = 1;
  insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre para la simulación');
  update public.instalacion
     set ajustes = jsonb_set(ajustes, '{inventario}', coalesce(ajustes -> 'inventario', '{}'::jsonb) || '{"negativas": false}'::jsonb)
   where id = 1;
  delete from public.user_roles where user_id = v_miembro and role like 'prueba-rls-%';

  select b.id into v_prov from public.inventario_bodegas b where b.codigo = 'PROVEEDOR' and b.sistema;
  select b.id into v_aju from public.inventario_bodegas b where b.codigo = 'AJUSTE' and b.sistema;
  insert into public.inventario_bodegas (codigo, nombre) values ('PRUEBA-RLS-B1', 'Prueba RLS bodega 1') returning id into v_b1;
  insert into public.inventario_bodegas (codigo, nombre) values ('PRUEBA-RLS-B2', 'Prueba RLS bodega 2') returning id into v_b2;
  insert into public.inventario_bodegas (codigo, nombre) values ('PRUEBA-RLS-B3', 'Prueba RLS bodega 3') returning id into v_b3;
  insert into public.inventario_bodegas (codigo, nombre) values ('PRUEBA-RLS-B4', 'Prueba RLS bodega 4') returning id into v_b4;
  insert into public.productos_unidades (clave, nombre, decimales) values
    ('prueba_rls_inv_caja', 'Prueba RLS inv caja', 0), ('prueba_rls_inv_par', 'Prueba RLS inv par', 0)
  on conflict do nothing;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-1', 'Prueba RLS inv uno') returning id into v_p1;
  insert into public.productos (codigo, nombre, seguimiento) values ('PRUEBA-RLS-INV-L', 'Prueba RLS inv lote', 'lote') returning id into v_pl;
  insert into public.productos (codigo, nombre, seguimiento) values ('PRUEBA-RLS-INV-S', 'Prueba RLS inv serie', 'serie') returning id into v_ps;
  insert into public.productos (codigo, nombre, tipo) values ('PRUEBA-RLS-INV-V', 'Prueba RLS inv servicio', 'servicio') returning id into v_pv;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-2', 'Prueba RLS inv negativas') returning id into v_p2;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-N', 'Prueba RLS inv negativo') returning id into v_pn;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-3', 'Prueba RLS inv conteo') returning id into v_p3;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-4', 'Prueba RLS inv sin costo') returning id into v_p4;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-6', 'Prueba RLS inv sin movimientos') returning id into v_p6;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-7', 'Prueba RLS inv caja') returning id into v_p7;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-8', 'Prueba RLS inv archivado') returning id into v_p8;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-9', 'Prueba RLS inv reverso') returning id into v_p9;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-C', 'Prueba RLS inv contado') returning id into v_pc;
  insert into public.productos (codigo, nombre) values ('PRUEBA-RLS-INV-T', 'Prueba RLS inv tope') returning id into v_pt;
  insert into public.productos_conversiones (producto_id, unidad, factor) values
    (v_ps, 'prueba_rls_inv_par', 2), (v_p7, 'prueba_rls_inv_caja', 12);
  insert into public.roles (name, permissions) values
    ('prueba-rls-inv-ver', array['app_inventario']),
    ('prueba-rls-inv-edit', array['app_inventario', 'edit_inventario']),
    ('prueba-rls-inv-pub', array['app_inventario', 'edit_inventario', 'publicar_inventario']),
    ('prueba-rls-inv-cos', array['app_inventario', 'edit_inventario', 'publicar_inventario', 'ver_costos']),
    ('prueba-rls-inv-prod', array['app_productos', 'edit_productos']);

  -- Permisos que la cuenta miembro ya tiene por un rol de la instalación: los
  -- casos que los niegan salen OMITIDO
  perform set_config('request.jwt.claims', v_jm, true);
  v_real_ver := public.puede_ver_app('inventario');
  v_real_edit := public.has_perm('edit_inventario');
  v_real_pub := public.has_perm('publicar_inventario');
  v_real_cos := public.has_perm('ver_costos');
  perform set_config('request.jwt.claims', '', true);

  -- Funciones temporales de la prueba (pg_temp, se deshacen con todo)
  create function pg_temp.prueba_rls_inv_rol(p_miembro uuid, p_rol text) returns void language plpgsql as $f$
  begin
    perform set_config('request.jwt.claims', '', true);
    delete from public.user_roles where user_id = p_miembro and role like 'prueba-rls-inv-%';
    if p_rol is not null then
      insert into public.user_roles (user_id, role) values (p_miembro, p_rol);
    end if;
  end;
  $f$;

  -- Documento con sus líneas y costos, como postgres. Cada línea: p
  -- (producto), c (cantidad), u (unidad), lote, vence, costo y contada
  create function pg_temp.prueba_rls_inv_doc(p_tipo text, p_bodega uuid, p_destino uuid, p_lineas jsonb, p_fecha date default null)
  returns uuid language plpgsql as $f$
  declare
    v_id uuid;
    v_linea uuid;
    x jsonb;
    i int := 0;
  begin
    perform set_config('request.jwt.claims', '', true);
    insert into public.inventario_documentos (tipo, fecha, bodega_id, bodega_destino_id)
    values (p_tipo, coalesce(p_fecha, (now() at time zone public.zona_instalacion())::date), p_bodega, p_destino)
    returning id into v_id;
    for x in select e.value from jsonb_array_elements(p_lineas) e loop
      i := i + 1;
      insert into public.inventario_lineas (documento_id, orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento, contada)
      values (v_id, i, (x ->> 'p')::uuid, x ->> 'u', (x ->> 'c')::numeric, x ->> 'lote', (x ->> 'vence')::date,
              coalesce((x ->> 'contada')::boolean, true))
      returning id into v_linea;
      if x ? 'costo' then
        insert into public.inventario_lineas_costos (linea_id, costo_unitario) values (v_linea, (x ->> 'costo')::numeric);
      end if;
    end loop;
    return v_id;
  end;
  $f$;

  -- Publicar o anular por RPC como la sesión de p_claims: 'publicado',
  -- 'anulado' o el SQLSTATE con la pista
  create function pg_temp.prueba_rls_inv_como(p_claims text, p_accion text, p_id uuid, p_motivo text default null)
  returns text language plpgsql as $f$
  declare
    v text;
    w text;
  begin
    perform set_config('request.jwt.claims', p_claims, true);
    set local role authenticated;
    begin
      if p_accion = 'publicar' then
        perform public.inventario_publicar(p_id);
        v := 'publicado';
      else
        perform public.inventario_anular(p_id, p_motivo);
        v := 'anulado';
      end if;
    exception when others then
      get stacked diagnostics w = pg_exception_hint;
      v := rtrim(sqlstate || ' ' || coalesce(w, ''));
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return v;
  end;
  $f$;

  -- Comprobaciones 36 y 37: claves con el saldo distinto del libro y
  -- productos con costos que no cuadran; '0/0' si todo cuadra
  create function pg_temp.prueba_rls_inv_cuadre() returns text language sql as $f$
    select (select count(*)
              from public.inventario_saldos s
              full outer join (select x.producto_id, x.bodega_id, x.lote_id, sum(x.q) as q
                                 from (select m.producto_id, m.hacia_id as bodega_id, m.lote_id, m.cantidad as q
                                         from public.inventario_movimientos m
                                       union all
                                       select m.producto_id, m.desde_id, m.lote_id, -m.cantidad from public.inventario_movimientos m) x
                                 join public.inventario_bodegas b on b.id = x.bodega_id and b.tipo = 'interna'
                                group by x.producto_id, x.bodega_id, x.lote_id) l
                on l.producto_id = s.producto_id and l.bodega_id = s.bodega_id
               and coalesce(l.lote_id, '00000000-0000-0000-0000-000000000000'::uuid)
                 = coalesce(s.lote_id, '00000000-0000-0000-0000-000000000000'::uuid)
             where coalesce(s.cantidad, 0) <> coalesce(l.q, 0))::text
        || '/' ||
           (select count(*)
              from public.inventario_costos c
              full outer join (select s.producto_id, sum(s.cantidad) as q from public.inventario_saldos s group by s.producto_id) s
                on s.producto_id = c.producto_id
             where coalesce(c.cantidad, 0) <> coalesce(s.q, 0) or (coalesce(c.cantidad, 0) = 0 and coalesce(c.valor, 0) <> 0))::text;
  $f$;

  -- 22.4 Con edit_inventario: alta mandando estado, número o autoría (sin
  -- grant de columna) y alta sin ellos, sellada; como postgres, alta fuera
  -- del estado inicial
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-edit');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  v := '';
  begin
    insert into public.inventario_documentos (tipo, bodega_id, estado) values ('entrada', v_b1, 'publicado');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.inventario_documentos (tipo, bodega_id, numero) values ('entrada', v_b1, 'EN-PRUEBA');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.inventario_documentos (tipo, bodega_id, created_by) values ('entrada', v_b1, v_otro);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.inventario_documentos (tipo, bodega_id) values ('entrada', v_b1) returning id into v_e1;
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  begin
    insert into public.inventario_documentos (tipo, bodega_id, estado) values ('entrada', v_b1, 'publicado');
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  v := substr(v, 4);
  select count(*) into v_n from public.inventario_documentos d
   where d.id = v_e1 and d.numero is null and d.estado = 'borrador' and d.created_by = v_miembro and d.updated_by = v_miembro;
  r := r || E'\n' || case when v = '42501 / 42501 / 42501 / entró / 23514 estados_inicial' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '22.4  con edit_inventario: alta con estado, número o autoría (sin grant) y alta sellada; postgres con estado publicado → 42501 ×3 / entró / 23514 estados_inicial / 1 · ' || v || ' / ' || v_n;

  -- 22.5 Líneas que la base rechaza: servicio, cantidad 0 en una entrada,
  -- 1,5 en und, producto con lote sin lote, sin seguimiento con lote, serie
  -- de 2 und y serie de 1 en una unidad de factor 2 (la regla usa cantidad ×
  -- factor y no la columna generada)
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  v := '';
  for v_j in select e.value from jsonb_array_elements(jsonb_build_array(
                 jsonb_build_object('p', v_pv, 'c', 1),
                 jsonb_build_object('p', v_p1, 'c', 0),
                 jsonb_build_object('p', v_p1, 'c', 1.5),
                 jsonb_build_object('p', v_pl, 'c', 1),
                 jsonb_build_object('p', v_p1, 'c', 1, 'lote', 'X1'),
                 jsonb_build_object('p', v_ps, 'c', 2, 'lote', 'S9'),
                 jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S9', 'u', 'prueba_rls_inv_par'))) e loop
    begin
      insert into public.inventario_lineas (documento_id, producto_id, unidad, cantidad, lote_codigo)
      values (v_e1, (v_j ->> 'p')::uuid, v_j ->> 'u', (v_j ->> 'c')::numeric, v_j ->> 'lote');
      v := v || ' / entró';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
    end;
  end loop;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v := substr(v, 4);
  r := r || E'\n' || case when v = '23514 inventario_servicio / 23514 inventario_cantidad / 23514 inventario_decimales / 23514 inventario_lote_requerido / 23514 inventario_sin_seguimiento / 23514 inventario_serie_unitaria / 23514 inventario_serie_unitaria' then 'OK      ' else 'FALLA   ' end || '22.5  líneas de un servicio, cantidad 0, 1,5 und, lote que falta o sobra, serie de 2 y serie de 1 × factor 2 → 23514 ×7 con su pista · ' || v;

  -- 22.6 Costo de una línea: sin ver_costos no entra; con él, mandar la
  -- huella no tiene grant y sin mandarla entra con la moneda base y la huella
  -- de la línea
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.inventario_lineas (documento_id, orden, producto_id, cantidad) values (v_e1, 1, v_p1, 10) returning id into v_l;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  if v_real_cos then
    r := r || E'\nOMITIDO 22.6  costo sin ver_costos · la cuenta miembro ya tiene ver_costos por un rol de la instalación';
    insert into public.inventario_lineas_costos (linea_id, costo_unitario) values (v_l, 100);
  else
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      insert into public.inventario_lineas_costos (linea_id, costo_unitario) values (v_l, 100);
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    reset role;
    perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-cos');
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      insert into public.inventario_lineas_costos (linea_id, costo_unitario, producto_id, unidad) values (v_l, 100, v_otro, 'prueba_rls_inv_caja');
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      insert into public.inventario_lineas_costos (linea_id, costo_unitario) values (v_l, 100);
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) into v_n from public.inventario_lineas_costos k
     where k.linea_id = v_l and k.costo_unitario = 100 and k.costo_unitario_moneda = v_moneda
       and k.producto_id = v_p1 and k.unidad = 'und' and k.created_by = v_miembro;
    r := r || E'\n' || case when v = '42501 / 42501 / entró' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '22.6  costo sin ver_costos; con ver_costos mandando la huella y sin mandarla → 42501 / 42501 / entró con moneda base y huella · ' || v || ' / ' || v_n;
  end if;

  -- 22.6b Un costo guardado en una moneda que ya no es la base (la moneda
  -- base cambió con el borrador abierto) no se edita: cambiar solo el importe
  -- se rechaza en vez de reinterpretarlo en la moneda nueva. La moneda vieja
  -- se simula saltando los triggers y se restaura al final.
  set local session_replication_role = replica;
  update public.inventario_lineas_costos k
     set costo_unitario_moneda = case when v_moneda = 'EUR' then 'USD' else 'EUR' end
   where k.linea_id = v_l;
  set local session_replication_role = origin;
  begin
    update public.inventario_lineas_costos k set costo_unitario = 200 where k.linea_id = v_l;
    v := 'entró';
  exception when others then
    get stacked diagnostics w = pg_exception_hint;
    v := sqlstate || ' ' || coalesce(w, '');
  end;
  set local session_replication_role = replica;
  update public.inventario_lineas_costos k set costo_unitario_moneda = v_moneda, costo_unitario = 100 where k.linea_id = v_l;
  set local session_replication_role = origin;
  r := r || E'\n' || case when v = '23514 inventario_moneda' then 'OK      ' else 'FALLA   ' end || '22.6b editar el importe de un costo guardado en una moneda que ya no es la base → 23514 inventario_moneda · ' || v;

  -- 22.7 Sin publicar_inventario no publica ni cambia el estado; con él,
  -- aplicar_transicion directo choca con el privilegio de columna (antes que
  -- la RLS) y el documento sigue en borrador sin movimientos
  if v_real_pub then
    r := r || E'\nOMITIDO 22.7  sin publicar_inventario · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-edit');
    v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_e1);
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      update public.inventario_documentos set estado = 'publicado' where id = v_e1;
      v := v || ' / cambió';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-pub');
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      perform public.aplicar_transicion('inventario_documento', v_e1, 'borrador', 'publicado');
      v := v || ' / cambió';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) into v_n from public.inventario_documentos d
     where d.id = v_e1 and d.estado = 'borrador'
       and not exists (select 1 from public.inventario_movimientos m where m.documento_id = v_e1);
    r := r || E'\n' || case when v = '42501 inventario_sin_permiso / 42501 / 42501' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '22.7  sin publicar_inventario publica y cambia el estado; con él, aplicar_transicion directo → 42501 ×3 y sigue en borrador · ' || v || ' / ' || v_n;
  end if;

  -- 22.8 Por RPC: entrada sin costo; la de 10 und a 100 con número de la
  -- serie, un movimiento PROVEEDOR → bodega, saldo 10, C 100 y la transición
  -- del miembro; authenticated sigue sin series_siguiente ni
  -- inventario_aplicar
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1)));
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-pub');
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-cos');
  w := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_e1);
  select case when w = 'publicado' and d.numero like s.prefijo || '%' then 'publicado con número' else w end into w
    from public.inventario_documentos d, public.series s where d.id = v_e1 and s.clave = 'inventario_entrada';
  v := v || ' / ' || w;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  select count(*) into v_n from public.inventario_movimientos m
   where m.documento_id = v_e1 and m.desde_id = v_prov and m.hacia_id = v_b1 and m.cantidad = 10 and m.autor_id = v_miembro;
  select count(*) into v_m from public.inventario_saldos s
   where s.producto_id = v_p1 and s.bodega_id = v_b1 and s.lote_id is null and s.cantidad = 10;
  select count(*) into v_k from public.inventario_costos k
   where k.producto_id = v_p1 and k.cantidad = 10 and k.valor = 1000 and k.costo_promedio = 100;
  v := v || ' / ' || v_n || v_m || v_k;
  select count(*) into v_n from public.audit_log a
   where a.action = 'estados.transicion' and a.entity = 'inventario_documento' and a.entity_id = v_e1::text and a.user_id = v_miembro;
  v := v || ' / ' || v_n || ' / '
       || case when has_function_privilege('authenticated', 'public.series_siguiente(text,date)', 'execute') then 'ejecuta' else 'no' end || ' '
       || case when has_function_privilege('authenticated', 'public.inventario_aplicar(uuid,boolean,text)', 'execute') then 'ejecuta' else 'no' end;
  r := r || E'\n' || case when v = '23514 inventario_sin_costo / publicado con número / 111 / 1 / no no' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.8  por RPC: entrada sin costo; con costo 100 por 10 und; series_siguiente e inventario_aplicar para authenticated → 23514 inventario_sin_costo / publicado con número, movimiento, saldo 10 y C 100 / transición del miembro / no no · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.9 Entrada de 10 a 130 (C 115), salida de 5 (−575, saldo 15) y salida
  -- de 20 (sin existencias, saldo 15)
  v_e2 := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'costo', 130)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_e2);
  select k.costo_promedio into v_x from public.inventario_costos k where k.producto_id = v_p1;
  v := v || case when v_x = 115 then ' C 115' else ' C ' || coalesce(v_x::text, '-') end;
  v_s1 := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 5)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_s1);
  select mv.valor into v_x from public.inventario_movimientos m join public.inventario_movimientos_valor mv on mv.movimiento_id = m.id
   where m.documento_id = v_s1;
  select s.cantidad into v_y from public.inventario_saldos s where s.producto_id = v_p1 and s.bodega_id = v_b1 and s.lote_id is null;
  v := v || case when v_x = -575 then ' -575' else ' ' || coalesce(v_x::text, '-') end || case when v_y = 15 then ' saldo 15' else ' saldo ' || coalesce(v_y::text, '-') end;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 20)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select s.cantidad into v_y from public.inventario_saldos s where s.producto_id = v_p1 and s.bodega_id = v_b1 and s.lote_id is null;
  v := v || case when v_y = 15 then ' saldo 15' else ' saldo ' || coalesce(v_y::text, '-') end;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado C 115 / publicado -575 saldo 15 / 23514 inventario_sin_existencias saldo 15' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.9  entrada de 10 a 130, salida de 5 y salida de 20 → C 115 / -575 saldo 15 / 23514 inventario_sin_existencias saldo 15 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.10 Traslado de 5 (saldos 10 y 5, C 115 sin cambio) y salida de los
  -- 15 que quedan, desde las dos bodegas (−1 150 y −575: V 0, C 115)
  v_d := pg_temp.prueba_rls_inv_doc('traslado', v_b1, v_b2, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 5)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_saldos s
   where s.producto_id = v_p1 and s.lote_id is null
     and ((s.bodega_id = v_b1 and s.cantidad = 10) or (s.bodega_id = v_b2 and s.cantidad = 5));
  select count(*) into v_m from public.inventario_costos k where k.producto_id = v_p1 and k.costo_promedio = 115 and k.valor = 1725;
  v := v || ' ' || v_n || ' ' || v_m;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10)));
  v_d2 := pg_temp.prueba_rls_inv_doc('salida', v_b2, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 5)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d) || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d2);
  select sum(mv.valor) into v_x from public.inventario_movimientos m join public.inventario_movimientos_valor mv on mv.movimiento_id = m.id
   where m.documento_id in (v_d, v_d2);
  select count(*) into v_k from public.inventario_costos k where k.producto_id = v_p1 and k.cantidad = 0 and k.valor = 0 and k.costo_promedio = 115;
  v := v || ' / ' || case when v_x = -1725 then '-1725' else coalesce(v_x::text, '-') end || ' ' || v_k;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado 2 1 / publicado / publicado / -1725 1' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.10 traslado de 5 y salida de los 15 desde las dos bodegas → saldos 10 y 5 con C 115 / -1725, V 0 y C 115 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.11 Libro, valor, saldos y costos: ni el miembro con los cuatro
  -- permisos ni el administrador insertan, cambian o borran; como postgres,
  -- el libro sigue inmutable
  v := '';
  foreach v_quien in array array[v_jm, v_ja] loop
    perform set_config('request.jwt.claims', v_quien, true);
    set local role authenticated;
    v_n := 0;
    foreach v_tabla in array array['inventario_movimientos', 'inventario_movimientos_valor', 'inventario_saldos', 'inventario_costos'] loop
      begin
        execute format('insert into public.%I default values', v_tabla);
        v_n := v_n + 1;
      exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
      end;
      begin
        execute format('update public.%I set %I = %I where false', v_tabla,
                       case when v_tabla = 'inventario_movimientos_valor' then 'valor' else 'cantidad' end,
                       case when v_tabla = 'inventario_movimientos_valor' then 'valor' else 'cantidad' end);
        v_n := v_n + 1;
      exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
      end;
      begin
        execute format('delete from public.%I where false', v_tabla);
        v_n := v_n + 1;
      exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
      end;
    end loop;
    reset role;
    v := v || ' / ' || v_n;
  end loop;
  perform set_config('request.jwt.claims', '', true);
  begin
    update public.inventario_movimientos m set cantidad = m.cantidad where m.documento_id = v_e1;
    w := 'cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; w := rtrim(sqlstate || ' ' || w);
  end;
  v := substr(v, 4) || ' / ' || w;
  r := r || E'\n' || case when v = '0 / 0 / 42501 inventario_libro_inmutable' then 'OK      ' else 'FALLA   ' end || '22.11 insert, update y delete en libro, valor, saldos y costos (miembro / admin, cuántos no dieron 42501); postgres cambia un movimiento → 0 / 0 / 42501 inventario_libro_inmutable · ' || v;

  -- 22.12 Línea y documento publicados: cambiar y borrar, como miembro con
  -- edit_inventario y como admin, no toca ninguna fila
  v := '';
  foreach v_quien in array array[v_jm, v_ja] loop
    perform set_config('request.jwt.claims', v_quien, true);
    set local role authenticated;
    begin
      update public.inventario_lineas set cantidad = 11 where documento_id = v_e1;
      get diagnostics v_n = row_count;
      v := v || ' / ' || v_n || ' filas';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
    end;
    begin
      delete from public.inventario_lineas where documento_id = v_e1;
      get diagnostics v_n = row_count;
      v := v || ' / ' || v_n || ' filas';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
    end;
    begin
      update public.inventario_documentos set referencia = 'Prueba RLS' where id = v_e1;
      get diagnostics v_n = row_count;
      v := v || ' / ' || v_n || ' filas';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
    end;
    begin
      delete from public.inventario_documentos where id = v_e1;
      get diagnostics v_n = row_count;
      v := v || ' / ' || v_n || ' filas';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
    end;
    reset role;
  end loop;
  perform set_config('request.jwt.claims', '', true);
  v := substr(v, 4);
  select count(*) into v_n from public.inventario_documentos d where d.id = v_e1 and d.estado = 'publicado' and d.referencia is null;
  select count(*) into v_m from public.inventario_lineas l where l.documento_id = v_e1 and l.cantidad = 10;
  r := r || E'\n' || case when v !~ '[1-9][0-9]* filas' and v_n = 1 and v_m = 1 then 'OK      ' else 'FALLA   ' end || '22.12 cambiar y borrar línea y documento publicados (miembro, admin) → 0 filas o 42501 estados_borrado, sin cambios · ' || v || ' / ' || v_n || v_m;

  -- 22.13 Por RPC: anular sin motivo; anular la entrada del 22.8 (ya salió);
  -- anular la salida del 22.9 (reverso +5 y +575 con su transición) y
  -- anularla otra vez
  v := pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_e1, null);
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_e1, 'Prueba RLS anula la entrada');
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_s1, 'Prueba RLS anula la salida');
  select count(*) into v_n from public.inventario_saldos s
   where s.producto_id = v_p1 and s.bodega_id = v_b1 and s.lote_id is null and s.cantidad = 5;
  select mv.valor into v_x from public.inventario_movimientos m join public.inventario_movimientos_valor mv on mv.movimiento_id = m.id
   where m.documento_id = v_s1 and m.revierte_id is not null;
  select count(*) into v_m from public.audit_log a
   where a.action = 'estados.transicion' and a.entity_id = v_s1::text and a.detail = 'publicado → anulado' and a.user_id = v_miembro;
  v := v || ' ' || v_n || ' ' || case when v_x = 575 then '+575' else coalesce(v_x::text, '-') end || ' ' || v_m;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_s1, 'Prueba RLS otra vez');
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = '22023 inventario_motivo / 23514 inventario_sin_existencias / anulado 1 +575 1 / 40001 estados_conflicto' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.13 anular sin motivo, la entrada ya salida, la salida y otra vez → 22023 / 23514 inventario_sin_existencias / anulado con saldo 5, +575 y transición / 40001 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.14 Fecha de bloqueo en ayer: publicar con fecha de anteayer como
  -- miembro y como admin; anular uno de anteayer publicado antes del cierre;
  -- publicar con fecha de mañana. Después se reabre
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'costo', 115)), v_hoy - 2);
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  insert into public.bloqueos (fecha, motivo) values (v_hoy - 1, 'Prueba RLS cierre de ayer');
  v_d2 := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'costo', 100)), v_hoy - 2);
  v_d3 := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'costo', 100)), v_hoy + 1);
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d2)
         || ' / ' || pg_temp.prueba_rls_inv_como(v_ja, 'publicar', v_d2)
         || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_d, 'Prueba RLS anula en lo cerrado')
         || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d3);
  insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre');
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado / 23514 bloqueo_periodo / 23514 bloqueo_periodo / 23514 bloqueo_periodo / 22023 inventario_fecha_futura' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.14 con cierre en ayer: publicar de anteayer (miembro y admin), anular uno de anteayer, publicar de mañana → 23514 bloqueo_periodo ×3 / 22023 inventario_fecha_futura · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.15 Lote: entrada con l-1 y vencimiento (crea L-1); salida de L-2;
  -- otra entrada de L-1 con otro vencimiento
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_pl, 'c', 5, 'lote', 'l-1', 'vence', v_hoy + 90, 'costo', 10)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_lotes l where l.producto_id = v_pl and l.codigo = 'L-1' and l.vencimiento = v_hoy + 90;
  v := v || ' ' || v_n;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_pl, 'c', 1, 'lote', 'L-2')));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_pl, 'c', 1, 'lote', 'L-1', 'vence', v_hoy + 120, 'costo', 10)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado 1 / 23514 inventario_lote_no_existe / 23514 inventario_lote_vencimiento' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.15 entrada con lote l-1 y vencimiento, salida de L-2, entrada de L-1 con otro vencimiento → publicado con L-1 / 23514 inventario_lote_no_existe / 23514 inventario_lote_vencimiento · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.16 Serie: entrada de S1; otra entrada de S1; salida de S1 dos veces
  -- en el mismo documento. Tras cada uno, ningún saldo del lote negativo y
  -- el total de S1 en 0 o 1
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S1', 'costo', 50)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select l.id into v_lote from public.inventario_lotes l where l.producto_id = v_ps and l.codigo = 'S1';
  select count(*) filter (where s.cantidad < 0), coalesce(sum(s.cantidad), 0) into v_n, v_x from public.inventario_saldos s where s.lote_id = v_lote;
  v := v || case when v_n = 0 and v_x in (0, 1) then ' bien' else ' mal' end;
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S1', 'costo', 50)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) filter (where s.cantidad < 0), coalesce(sum(s.cantidad), 0) into v_n, v_x from public.inventario_saldos s where s.lote_id = v_lote;
  v := v || case when v_n = 0 and v_x in (0, 1) then ' bien' else ' mal' end;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S1'), jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S1')));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) filter (where s.cantidad < 0), coalesce(sum(s.cantidad), 0) into v_n, v_x from public.inventario_saldos s where s.lote_id = v_lote;
  v := v || case when v_n = 0 and v_x in (0, 1) then ' bien' else ' mal' end;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado bien / 23514 inventario_serie_repetida bien / 23514 inventario_sin_existencias bien' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.16 entrada de la serie S1, otra entrada de S1, salida de S1 dos veces → publicado / 23514 inventario_serie_repetida / 23514 inventario_sin_existencias, S1 en 0 o 1 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.17 Negativas admitidas: salida mayor que el saldo de un producto sin
  -- lote (entra, -3); de un producto con lote (no); con "negativas": "true"
  -- en texto (falla cerrado)
  update public.instalacion set ajustes = jsonb_set(ajustes, '{inventario,negativas}', 'true'::jsonb) where id = 1;
  v_neg := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p2, 'c', 3)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_neg);
  select s.cantidad into v_x from public.inventario_saldos s where s.producto_id = v_p2 and s.bodega_id = v_b1 and s.lote_id is null;
  v := v || case when v_x = -3 then ' saldo -3' else ' saldo ' || coalesce(v_x::text, '-') end;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_pl, 'c', 100, 'lote', 'L-1')));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  update public.instalacion set ajustes = jsonb_set(ajustes, '{inventario,negativas}', '"true"'::jsonb) where id = 1;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p2, 'c', 1)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  update public.instalacion set ajustes = jsonb_set(ajustes, '{inventario,negativas}', 'true'::jsonb) where id = 1;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado saldo -3 / 23514 inventario_sin_existencias / 23514 inventario_sin_existencias' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.17 con negativas: salida mayor que el saldo sin lote, con lote, y con "true" en texto → publicado saldo -3 / 23514 / 23514 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.36 Reverso de una salida sin costo (producto nunca valorado, con
  -- negativas): entra con valor 0 y el costo promedio sigue nulo
  v := pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_neg, 'Prueba RLS anula la salida sin costo');
  select mv.valor, mv.costo_unitario into v_x, v_y
    from public.inventario_movimientos m join public.inventario_movimientos_valor mv on mv.movimiento_id = m.id
   where m.documento_id = v_neg and m.revierte_id is not null;
  select count(*) into v_n from public.inventario_costos k
   where k.producto_id = v_p2 and k.cantidad = 0 and k.valor = 0 and k.costo_promedio is null;
  v := v || case when v_x = 0 and v_y is null then ' valor 0' else ' valor ' || coalesce(v_x::text, '-') end || ' ' || v_n;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'anulado valor 0 1' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.36 anular una salida sin costo de un producto nunca valorado → anulado con valor 0 y C nulo · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.32 Negativas: un saldo de -10 sin lote; desactivarlas; entrada de 5
  -- (sube a -5); salida de 1 (no); archivar la bodega con -5 (no) y otra con
  -- historial y saldos en 0 (sí)
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b3, null, jsonb_build_array(jsonb_build_object('p', v_pn, 'c', 10)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  update public.instalacion set ajustes = jsonb_set(ajustes, '{inventario,negativas}', 'false'::jsonb) where id = 1;
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b3, null, jsonb_build_array(jsonb_build_object('p', v_pn, 'c', 5, 'costo', 10)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select s.cantidad into v_x from public.inventario_saldos s where s.producto_id = v_pn and s.bodega_id = v_b3 and s.lote_id is null;
  v := v || case when v_x = -5 then ' saldo -5' else ' saldo ' || coalesce(v_x::text, '-') end;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b3, null, jsonb_build_array(jsonb_build_object('p', v_pn, 'c', 1)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.inventario_bodegas set archivado_en = now() where id = v_b3;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    update public.inventario_bodegas set archivado_en = now() where id = v_b2;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado / publicado saldo -5 / 23514 inventario_sin_existencias / 23514 inventario_bodega_con_existencias / 1 filas' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.32 saldo -10, sin negativas: entrada de 5, salida de 1, archivar con -5 y con saldos en 0 → publicado saldo -5 / 23514 / 23514 inventario_bodega_con_existencias / 1 filas · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.18 Con edit_productos: seguimiento y tipo de un producto con
  -- movimientos; archivar uno con existencias; seguimiento de uno sin
  -- movimientos, con su fila en el historial
  insert into public.user_roles (user_id, role) values (v_miembro, 'prueba-rls-inv-prod');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  v := '';
  begin
    update public.productos set seguimiento = 'lote' where id = v_p1;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    update public.productos set tipo = 'servicio' where id = v_p1;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    update public.productos set archivado_en = now() where id = v_p1;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    update public.productos set seguimiento = 'lote' where id = v_p6;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v := substr(v, 4);
  select count(*) into v_n from public.productos_cambios k
   where k.entidad = 'producto' and k.entidad_id = v_p6::text and k.operacion = 'update' and 'seguimiento' = any (k.campos);
  r := r || E'\n' || case when v = '23514 inventario_seguimiento_fijo / 23514 inventario_tipo_fijo / 23514 inventario_con_existencias / 1 filas' and v_n = 1 then 'OK      ' else 'FALLA   ' end || '22.18 seguimiento y tipo con movimientos, archivar con existencias, seguimiento sin movimientos → 23514 ×3 con su pista / 1 filas con historial · ' || v || ' / ' || v_n;

  -- 22.19 Conteo: el saldo visto no cambia al escribir lo contado; otra
  -- salida lo deja viejo y la publicación falla; Actualizar saldos y publica
  -- la diferencia hacia AJUSTE
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-cos');
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p3, 'c', 10, 'costo', 50)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d2 := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, '[]'::jsonb);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.inventario_lineas (documento_id, orden, producto_id, cantidad) values (v_d2, 1, v_p3, 8) returning id into v_l;
  reset role;
  v_d3 := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p3, 'c', 1)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d3);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  update public.inventario_lineas set cantidad = 7 where id = v_l;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select l.cantidad_sistema into v_x from public.inventario_lineas l where l.id = v_l;
  v := v || case when v_x = 10 then ' / sin cambio' else ' / cambió a ' || coalesce(v_x::text, '-') end;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d2);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  update public.inventario_lineas set cantidad_sistema = null where documento_id = v_d2;
  reset role;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d2);
  select count(*) into v_n from public.inventario_movimientos m
   where m.documento_id = v_d2 and m.desde_id = v_b1 and m.hacia_id = v_aju and m.cantidad = 2;
  v := v || ' ' || v_n;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado / publicado / sin cambio / 40001 inventario_conteo_desactualizado / publicado 1' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.19 conteo: escribir lo contado, salida en medio, publicar, actualizar saldos y publicar → sin cambio / 40001 inventario_conteo_desactualizado / publicado con 2 hacia AJUSTE · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.20 Conteo positivo de un producto sin costo previo: sin costo en la
  -- línea no se valora; con costo, C es el de la línea
  v_d := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p4, 'c', 5)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select l.id into v_l from public.inventario_lineas l where l.documento_id = v_d;
  insert into public.inventario_lineas_costos (linea_id, costo_unitario) values (v_l, 20);
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_costos k
   where k.producto_id = v_p4 and k.cantidad = 5 and k.valor = 100 and k.costo_promedio = 20;
  v := v || ' ' || v_n;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = '23514 inventario_sin_costo / publicado 1' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.20 conteo positivo sin costo previo, sin y con costo en la línea → 23514 inventario_sin_costo / publicado con C 20 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.21 Bodegas: archivar una con saldo positivo; crear una virtual o del
  -- sistema (sin grant); renombrar o borrar PROVEEDOR como admin
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  v := '';
  begin
    update public.inventario_bodegas set archivado_en = now() where id = v_b1;
    v := v || ' / cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    insert into public.inventario_bodegas (codigo, nombre, tipo) values ('PRUEBA-RLS-BX', 'Prueba RLS virtual', 'proveedor');
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  begin
    insert into public.inventario_bodegas (codigo, nombre, sistema) values ('PRUEBA-RLS-BY', 'Prueba RLS del sistema', true);
    v := v || ' / entró';
  exception when others then v := v || ' / ' || sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', v_ja, true);
  set local role authenticated;
  begin
    update public.inventario_bodegas set nombre = 'Prueba RLS proveedores' where id = v_prov;
    v := v || ' / cambió';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  begin
    delete from public.inventario_bodegas where id = v_prov;
    v := v || ' / borró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v := substr(v, 4);
  r := r || E'\n' || case when v = '23514 inventario_bodega_con_existencias / 42501 / 42501 / 23514 inventario_bodega_sistema / 23514 inventario_bodega_sistema' then 'OK      ' else 'FALLA   ' end || '22.21 archivar con saldo, crear virtual o del sistema, renombrar y borrar PROVEEDOR como admin → 23514 / 42501 ×2 / 23514 inventario_bodega_sistema ×2 · ' || v;

  -- 22.22 Línea en un documento publicado por insert directo; costo de una
  -- línea de salida
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    insert into public.inventario_lineas (documento_id, producto_id, cantidad) values (v_e1, v_p1, 1);
    v := 'entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  v_sal := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1)));
  select l.id into v_l from public.inventario_lineas l where l.documento_id = v_sal;
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    insert into public.inventario_lineas_costos (linea_id, costo_unitario) values (v_l, 1);
    v := v || ' / entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = '42501 inventario_no_borrador / 23514 inventario_costo_tipo' then 'OK      ' else 'FALLA   ' end || '22.22 línea en un publicado y costo de una línea de salida → 42501 inventario_no_borrador / 23514 inventario_costo_tipo · ' || v;

  -- 22.23 Módulo inactivo: el miembro con los cuatro permisos no lee ni
  -- publica
  update public.modulos_instalacion set activo = false where slug = 'inventario';
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    select count(*) into v_n from public.inventario_movimientos;
    v := v_n || ' filas';
  exception when others then v := sqlstate;
  end;
  reset role;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_sal);
  update public.modulos_instalacion set activo = true where slug = 'inventario';
  r := r || E'\n' || case when v = '0 filas / 42501 inventario_sin_permiso' then 'OK      ' else 'FALLA   ' end || '22.23 módulo inactivo: miembro con los cuatro permisos lee y publica → 0 filas / 42501 · ' || v;

  -- 22.24 Anónimo: sin lectura de las diez tablas ni EXECUTE en las
  -- funciones de la API (cuántos no dieron 42501)
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  v_n := 0;
  foreach v_tabla in array array['inventario_bodegas', 'inventario_lotes', 'inventario_documentos', 'inventario_lineas',
                                 'inventario_lineas_costos', 'inventario_movimientos', 'inventario_movimientos_valor',
                                 'inventario_saldos', 'inventario_costos', 'inventario_niveles'] loop
    begin
      execute format('select count(*) from public.%I', v_tabla);
      v_n := v_n + 1;
    exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
    end;
  end loop;
  begin
    perform public.inventario_publicar(v_sal);
    v_n := v_n + 1;
  exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
  end;
  begin
    perform public.inventario_anular(v_sal, 'Prueba RLS anónimo');
    v_n := v_n + 1;
  exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
  end;
  begin
    perform public.inventario_saldos_buscar();
    v_n := v_n + 1;
  exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
  end;
  begin
    perform public.inventario_kardex(v_p1);
    v_n := v_n + 1;
  exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
  end;
  begin
    perform public.inventario_importar_conteo(v_sal, '[]'::jsonb, true);
    v_n := v_n + 1;
  exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v_n = 0 then 'OK      ' else 'FALLA   ' end || '22.24 anon lee las diez tablas y ejecuta publicar, anular, saldos, kardex e importar → 0 sin 42501 · ' || v_n;

  -- 22.25 Publicar un documento de 500 líneas (TOPE_LINEAS) como
  -- authenticated: tiene que caber holgado en su statement_timeout
  insert into public.inventario_documentos (tipo, bodega_id) values ('entrada', v_b1) returning id into v_d;
  insert into public.inventario_lineas (documento_id, orden, producto_id, cantidad)
  select v_d, g, v_pt, 1 from generate_series(1, 500) g;
  insert into public.inventario_lineas_costos (linea_id, costo_unitario)
  select l.id, 10 from public.inventario_lineas l where l.documento_id = v_d;
  select coalesce((select substr(o, char_length('statement_timeout=') + 1)
                     from pg_catalog.pg_roles x, unnest(x.rolconfig) o
                    where x.rolname = 'authenticated' and o like 'statement_timeout=%'), 'sin tope')
    into v_tope;
  v_t0 := clock_timestamp();
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_ms := (extract(epoch from clock_timestamp() - v_t0) * 1000)::int;
  select count(*) into v_n from public.inventario_movimientos m where m.documento_id = v_d;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado' and v_n = 500 and v_ms < 4000 and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.25 publicar 500 líneas como authenticated en menos de 4 s → publicado con 500 movimientos · ' || v || ' ' || v_n || ' en ' || v_ms || ' ms (statement_timeout de authenticated: ' || v_tope || ') · cuadre ' || v_cuadre;

  -- 22.26 Importar saldos iniciales: simulado con tres filas (válida,
  -- código inexistente y lote que falta) no escribe; real, una línea
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-edit');
  v_ci := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, '[]'::jsonb);
  v_j := jsonb_build_array(jsonb_build_object('fila', 1, 'codigo', 'prueba-rls-inv-1', 'cantidad', '4'),
                           jsonb_build_object('fila', 2, 'codigo', 'PRUEBA-RLS-NO-EXISTE', 'cantidad', '1'),
                           jsonb_build_object('fila', 3, 'codigo', 'PRUEBA-RLS-INV-L', 'cantidad', '1'));
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    v_res := public.inventario_importar_conteo(v_ci, v_j, true);
    v := (v_res ->> 'crear') || ' / ' || (v_res ->> 'error');
  exception when others then get stacked diagnostics w = pg_exception_hint; v := rtrim(sqlstate || ' ' || w);
  end;
  select count(*) into v_n from public.inventario_lineas l where l.documento_id = v_ci;
  v := v || ' / ' || v_n || ' líneas';
  begin
    v_res := public.inventario_importar_conteo(v_ci, v_j, false);
    v := v || ' / ' || (v_res ->> 'crear');
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.inventario_lineas l
   where l.documento_id = v_ci and l.creado_via = 'importacion' and l.producto_id = v_p1 and l.cantidad = 4;
  v := v || ' / ' || v_n;
  r := r || E'\n' || case when v = '1 / 2 / 0 líneas / 1 / 1' then 'OK      ' else 'FALLA   ' end || '22.26 importar conteo simulado con fila válida, código inexistente y lote que falta; luego real → 1 / 2 / 0 líneas / 1 / 1 importada · ' || v;

  -- 22.27 inventario_aplicar como miembro con todos los permisos: sin
  -- privilegio
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-cos');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    perform public.inventario_aplicar(v_sal, false, null);
    v := 'ejecutó';
  exception when others then v := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  r := r || E'\n' || case when v = '42501' then 'OK      ' else 'FALLA   ' end || '22.27 miembro con todos los permisos ejecuta inventario_aplicar → 42501 · ' || v;

  -- 22.28 Con edit_inventario: borrar una línea con costo de un borrador y
  -- el borrador con sus líneas y costos (en cascada, sin huérfanos)
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_p1, 'c', 1, 'costo', 5), jsonb_build_object('p', v_p1, 'c', 2, 'costo', 5)));
  select array_agg(l.id order by l.orden) into v_lineas from public.inventario_lineas l where l.documento_id = v_d;
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-edit');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    delete from public.inventario_lineas where id = v_lineas[1];
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := rtrim(sqlstate || ' ' || w);
  end;
  begin
    delete from public.inventario_documentos where id = v_d;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from public.inventario_lineas l where l.id = any (v_lineas);
  select count(*) into v_m from public.inventario_lineas_costos k where k.linea_id = any (v_lineas);
  v := v || ' / ' || v_n || ' ' || v_m;
  r := r || E'\n' || case when v = '1 filas / 1 filas / 0 0' then 'OK      ' else 'FALLA   ' end || '22.28 borrar una línea con costo y el borrador con líneas y costos → 1 filas / 1 filas / sin huérfanos · ' || v;

  -- 22.29 Conteo con saldo 10: dos líneas del mismo producto con 6 y 4 (sin
  -- movimiento), con 6 y 3 (1 hacia AJUSTE); serie contada en 0 (1 hacia
  -- AJUSTE, lote en 0); serie en 0 + 1 en dos líneas (sin movimiento)
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-cos');
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_pc, 'c', 10, 'costo', 20)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_pc, 'c', 6), jsonb_build_object('p', v_pc, 'c', 4)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_movimientos m where m.documento_id = v_d;
  v := v || ' ' || v_n;
  v_d := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_pc, 'c', 6), jsonb_build_object('p', v_pc, 'c', 3)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_movimientos m
   where m.documento_id = v_d and m.desde_id = v_b1 and m.hacia_id = v_aju and m.cantidad = 1;
  v := v || ' ' || v_n;
  v_d := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 0, 'lote', 'S1')));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_movimientos m
   where m.documento_id = v_d and m.desde_id = v_b1 and m.hacia_id = v_aju and m.cantidad = 1;
  select coalesce(sum(s.cantidad), 0) into v_x from public.inventario_saldos s where s.lote_id = v_lote;
  v := v || ' ' || v_n || case when v_x = 0 then ' lote 0' else ' lote ' || v_x::text end;
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S3', 'costo', 50)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_ps, 'c', 0, 'lote', 'S3'), jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S3')));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  select count(*) into v_n from public.inventario_movimientos m where m.documento_id = v_d;
  v := v || ' ' || v_n;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado / publicado 0 / publicado 1 / publicado 1 lote 0 / publicado / publicado 0' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.29 conteo de 6 + 4 y de 6 + 3 contra 10, serie contada en 0, serie en 0 + 1 → sin movimiento / 1 hacia AJUSTE / 1 y lote en 0 / sin movimiento · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.30 Huella del costo: costo por caja; quien no ve costos cambia la
  -- unidad a und; publicar falla; con el costo escrito de nuevo, publica
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(
           jsonb_build_object('p', v_p7, 'c', 1, 'u', 'prueba_rls_inv_caja', 'costo', 120)));
  select l.id into v_l from public.inventario_lineas l where l.documento_id = v_d;
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-edit');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.inventario_lineas set unidad = 'und' where id = v_l;
    get diagnostics v_n = row_count;
    v := v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-cos');
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    update public.inventario_lineas_costos set costo_unitario = 10 where linea_id = v_l;
    get diagnostics v_n = row_count;
    v := v || ' / ' || v_n || ' filas';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
  end;
  reset role;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = '1 filas / 23514 inventario_costo_desactualizado / 1 filas / publicado' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.30 costo por caja, unidad cambiada a und sin ver costos, publicar, reescribir el costo y publicar → 1 filas / 23514 inventario_costo_desactualizado / 1 filas / publicado · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.31 Archivados: borrador con un producto archivado después; con la
  -- bodega archivada; salida, archivar el producto (saldo 0) y anularla: el
  -- reverso entra y la comprobación 42 lo avisa; restaurado, una salida pasa
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p8, 'c', 1, 'costo', 5)));
  update public.productos set archivado_en = now() where id = v_p8;
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b4, null, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'costo', 5)));
  update public.inventario_bodegas set archivado_en = now() where id = v_b4;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p9, 'c', 2, 'costo', 10)));
  v_d2 := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p9, 'c', 2)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d) || ' ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d2);
  update public.productos set archivado_en = now() where id = v_p9;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_d2, 'Prueba RLS reverso a un archivado');
  select count(*) into v_n from public.inventario_saldos s join public.productos p on p.id = s.producto_id
   where s.cantidad <> 0 and p.archivado_en is not null and p.id = v_p9;
  v := v || case when v_n > 0 then ' con aviso' else ' sin aviso' end;
  update public.productos set archivado_en = null where id = v_p9;
  v_d := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_p9, 'c', 2)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = '23514 inventario_producto_archivado / 23514 inventario_bodega_archivada / publicado publicado / anulado con aviso / publicado' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.31 producto archivado, bodega archivada, reverso a un archivado y salida tras restaurar → 23514 ×2 / anulado con aviso de la 42 / publicado · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.33 Serie que vuelve: entrada de S2 (A), salida (B), entrada (C);
  -- anular B dejaría S2 dos veces
  v_d := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S2', 'costo', 50)));
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_d2 := pg_temp.prueba_rls_inv_doc('salida', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S2')));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d2);
  v_d3 := pg_temp.prueba_rls_inv_doc('entrada', v_b1, null, jsonb_build_array(jsonb_build_object('p', v_ps, 'c', 1, 'lote', 'S2', 'costo', 60)));
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d3);
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_d2, 'Prueba RLS serie que vuelve');
  select coalesce(sum(s.cantidad), 0) into v_x
    from public.inventario_saldos s join public.inventario_lotes l on l.id = s.lote_id
   where l.producto_id = v_ps and l.codigo = 'S2';
  v := v || case when v_x = 1 then ' total 1' else ' total ' || v_x::text end;
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = 'publicado / publicado / publicado / 23514 inventario_serie_repetida total 1' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.33 serie S2 entra, sale y vuelve a entrar; anular la salida → 23514 inventario_serie_repetida con S2 en 1 · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.34 Conteo con líneas sin contar (Añadir productos con saldo): no se
  -- publica; marcadas, sí
  v_d := pg_temp.prueba_rls_inv_doc('conteo', v_b1, null, '[]'::jsonb);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  insert into public.inventario_lineas (documento_id, orden, producto_id, cantidad, contada) values (v_d, 1, v_pc, 9, false);
  reset role;
  v := pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  update public.inventario_lineas set contada = true where documento_id = v_d;
  reset role;
  v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_d);
  v_cuadre := pg_temp.prueba_rls_inv_cuadre();
  r := r || E'\n' || case when v = '23514 inventario_conteo_sin_contar / publicado' and v_cuadre = '0/0' then 'OK      ' else 'FALLA   ' end || '22.34 conteo con líneas sin contar y luego marcadas → 23514 inventario_conteo_sin_contar / publicado · ' || v || ' · cuadre ' || v_cuadre;

  -- 22.35 Bajo el mínimo: un producto sin fila de saldo y uno agotado (saldo
  -- 0) salen con cantidad 0 y nivel bajo
  perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-edit');
  perform set_config('request.jwt.claims', v_jm, true);
  set local role authenticated;
  begin
    insert into public.inventario_niveles (producto_id, bodega_id, minimo) values (v_p6, v_b1, 5), (v_p9, v_b1, 5);
    v := 'entró';
  exception when others then get stacked diagnostics w = pg_exception_hint; v := rtrim(sqlstate || ' ' || w);
  end;
  select count(*) into v_n
    from public.inventario_saldos_buscar(p_q => 'PRUEBA-RLS-INV', p_bodega => v_b1, p_nivel => 'bajo', p_limite => 200) x
   where x.producto_id in (v_p6, v_p9) and x.cantidad = 0 and x.nivel = 'bajo';
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v := v || ' / ' || v_n;
  r := r || E'\n' || case when v = 'entró / 2' then 'OK      ' else 'FALLA   ' end || '22.35 mínimo 5 para uno sin saldo y uno agotado; saldos bajo el mínimo → entró / 2 con cantidad 0 y nivel bajo · ' || v;

  -- 22.3 Con app_inventario sin edit_inventario: no crea documentos ni
  -- niveles y no cambia bodegas ni vencimientos
  if v_real_edit then
    r := r || E'\nOMITIDO 22.3  solo app_inventario · la cuenta miembro ya tiene edit_inventario por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-ver');
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      insert into public.inventario_documentos (tipo, bodega_id) values ('entrada', v_b1);
      v := 'entró';
    exception when others then v := sqlstate;
    end;
    begin
      update public.inventario_bodegas set nombre = 'Prueba RLS renombrada' where id = v_b1;
      get diagnostics v_n = row_count;
      v := v || ' / ' || v_n || ' filas';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      insert into public.inventario_niveles (producto_id, bodega_id, minimo) values (v_p1, v_b1, 1);
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    begin
      update public.inventario_lotes set vencimiento = v_hoy + 1 where producto_id = v_pl;
      get diagnostics v_n = row_count;
      v := v || ' / ' || v_n || ' filas';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    r := r || E'\n' || case when v = '42501 / 0 filas / 42501 / 0 filas' then 'OK      ' else 'FALLA   ' end || '22.3  con app_inventario: crea un documento, renombra una bodega, pone un nivel y cambia un vencimiento → 42501 / 0 filas / 42501 / 0 filas · ' || v;
  end if;

  -- 22.2 Con app_inventario sin ver_costos: lee saldos, documentos y
  -- movimientos; nada de las tres tablas de costo, tampoco con filtros y
  -- agregados; kardex y saldos (con y sin nivel) con el costo nulo
  if v_real_cos then
    r := r || E'\nOMITIDO 22.2  lectura sin ver_costos · la cuenta miembro ya tiene ver_costos por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_inv_rol(v_miembro, 'prueba-rls-inv-ver');
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    v := case when (select count(*) from public.inventario_saldos) > 0 and (select count(*) from public.inventario_documentos) > 0
                   and (select count(*) from public.inventario_movimientos) > 0 then 'lee ×3' else 'no lee' end;
    select (select count(*) from public.inventario_costos) + (select count(*) from public.inventario_movimientos_valor)
         + (select count(*) from public.inventario_lineas_costos)
         + (select count(*) from public.inventario_costos k where k.valor > 0)
         + (select count(*) from public.inventario_costos k where k.costo_promedio is not null)
         + (select count(*) from public.inventario_movimientos_valor mv where mv.valor > 0)
      into v_n;
    v := v || ' / ' || v_n || case when (select sum(k.valor) from public.inventario_costos k) is null
                                     and (select sum(mv.valor) from public.inventario_movimientos_valor mv) is null
                                   then ' nulos' else ' con valor' end;
    select count(*), count(*) filter (where x.costo_unitario is not null or x.valor is not null
                                         or x.costo_promedio_despues is not null or x.moneda is not null)
      into v_n, v_m from public.inventario_kardex(v_p1) x;
    v := v || ' / kardex ' || case when v_n > 0 and v_m = 0 then 'sin costo' else v_n || ' ' || v_m end;
    select count(*), count(*) filter (where x.costo_promedio is not null or x.valor is not null or x.moneda is not null)
      into v_n, v_m from public.inventario_saldos_buscar(p_q => 'PRUEBA-RLS-INV', p_limite => 200) x;
    v := v || ' / saldos ' || case when v_n > 0 and v_m = 0 then 'sin costo' else v_n || ' ' || v_m end;
    select count(*), count(*) filter (where x.costo_promedio is not null or x.valor is not null or x.moneda is not null)
      into v_n, v_m from public.inventario_saldos_buscar(p_q => 'PRUEBA-RLS-INV', p_nivel => 'bajo', p_limite => 200) x;
    v := v || ' / niveles ' || case when v_n > 0 and v_m = 0 then 'sin costo' else v_n || ' ' || v_m end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    r := r || E'\n' || case when v = 'lee ×3 / 0 nulos / kardex sin costo / saldos sin costo / niveles sin costo' then 'OK      ' else 'FALLA   ' end || '22.2  con app_inventario sin ver_costos: saldos, documentos y movimientos; costos con filtros y agregados; kardex y saldos → lee ×3 / 0 nulos / sin costo ×3 · ' || v;
  end if;

  -- 22.1 Solo miembro (sin roles de prueba), con el módulo activo y filas en
  -- todo: no lee las diez tablas, no crea, no publica, no anula ni importa
  if v_real_ver then
    r := r || E'\nOMITIDO 22.1  solo miembro · la cuenta miembro ya ve Existencias por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_inv_rol(v_miembro, null);
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    v_n := 0;
    foreach v_tabla in array array['inventario_bodegas', 'inventario_lotes', 'inventario_documentos', 'inventario_lineas',
                                   'inventario_lineas_costos', 'inventario_movimientos', 'inventario_movimientos_valor',
                                   'inventario_saldos', 'inventario_costos', 'inventario_niveles'] loop
      execute format('select count(*) from public.%I', v_tabla) into v_k;
      v_n := v_n + v_k;
    end loop;
    v := v_n || ' filas';
    begin
      insert into public.inventario_documentos (tipo, bodega_id) values ('entrada', v_b1);
      v := v || ' / entró';
    exception when others then v := v || ' / ' || sqlstate;
    end;
    reset role;
    v := v || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'publicar', v_sal)
           || ' / ' || pg_temp.prueba_rls_inv_como(v_jm, 'anular', v_e2, 'Prueba RLS sin permiso');
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      perform public.inventario_importar_conteo(v_ci, '[]'::jsonb, true);
      v := v || ' / importó';
    exception when others then get stacked diagnostics w = pg_exception_hint; v := v || ' / ' || rtrim(sqlstate || ' ' || w);
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    select count(*) into v_n from public.inventario_documentos d
     where (d.id = v_sal and d.estado = 'borrador') or (d.id = v_e2 and d.estado = 'publicado');
    r := r || E'\n' || case when v = '0 filas / 42501 / 42501 inventario_sin_permiso / 42501 inventario_sin_permiso / 42501 inventario_importar' and v_n = 2 then 'OK      ' else 'FALLA   ' end || '22.1  solo miembro lee las diez tablas, crea, publica, anula e importa → 0 filas / 42501 ×4 y nada cambia · ' || v || ' / ' || v_n;
  end if;

  perform pg_temp.prueba_rls_inv_rol(v_miembro, null);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 23) Terceros: permisos, identificación, roles, historial, referencias, importación y exportación ============
-- 25-terceros.sql con terceros activo en la transacción (se deshace). Roles
-- de prueba prueba-rls-ter-ver (app_terceros), -edit (más edit_terceros),
-- -exp (más exportar_terceros), -solo-edit (edit_terceros sin lectura),
-- -compras (app_compras) y -pub (lectura, edición y el permiso de la
-- transición de prueba), que se asignan y quitan a la cuenta miembro como
-- postgres entre casos. Para las referencias, postgres crea las tablas
-- prueba_rls_ter_docs (con máquina de estados: borrador y publicado) y
-- prueba_rls_ter_opc (tercero opcional) y les aplica
-- terceros_aplicar_referencia. Cada sentencia de una sesión corre en
-- pg_temp.prueba_rls_ter_como, que devuelve «entró», «N filas», el valor
-- leído o el SQLSTATE con su pista o su restricción. Los correos se arman
-- con chr(64). Los casos corren en el orden en que se apoyan; 23.2 y 23.1
-- van al final, con filas en todo. Los del vínculo con el CRM (23.31 y
-- 23.32) llegan con 25b-terceros-crm.sql.
do $$
declare
  r text := '';
  v text;
  w text;
  v_x text;
  v_n int;
  v_m int;
  v_k int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_jm text;
  v_ja text;
  v_otro uuid := gen_random_uuid();
  v_real_ver boolean;
  v_real_edit boolean;
  v_real_exp boolean;
  v_correo text := 'PRUEBA.RLS' || chr(64) || 'EJEMPLO.TEST';
  v_f uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_t1 uuid := gen_random_uuid();
  v_t4 uuid := gen_random_uuid();
  v_t8 uuid := gen_random_uuid();
  v_t9 uuid := gen_random_uuid();
  v_td uuid := gen_random_uuid();
  v_ta uuid := gen_random_uuid();
  v_tb uuid := gen_random_uuid();
  v_c2 uuid := gen_random_uuid();
  v_c3 uuid := gen_random_uuid();
  v_d1 uuid := gen_random_uuid();
  v_da uuid := gen_random_uuid();
  v_db uuid := gen_random_uuid();
  v_d28 uuid := gen_random_uuid();
  v_t0 timestamptz;
  v_ms int;
  v_tope text;
  v_caso text := '23';
  -- Números de documento libres en la base (los elige la preparación)
  v_doc_f text;
  v_nit1 text;
  v_dv1 int;
  v_nit1f text;
  v_dvmal int;
  v_nit4 text;
  v_dv4 int;
  v_cc9 text;
  v_ce text;
  v_ce_k int;
  v_cc_td text;
  v_nit18 text;
  v_nit18f text;
  v_nit20 text;
  v_pegado text;
  v_diez text;
  v_lote int;
  v_nit27a text;
  v_nit27b text;
  v_nit27c text;
  v_nit27d text;
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.terceros') is null or to_regprocedure('public.terceros_importar(jsonb,boolean)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 23    terceros · falta 25-terceros.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 23    terceros · faltan las cuentas miembro o admin', true);
    return;
  end if;
  v_jm := json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text;
  v_ja := json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text;

  -- Datos de prueba, como postgres: módulo activo, roles de prueba y un
  -- tercero fijo con rol, contacto e historial
  perform set_config('request.jwt.claims', '', true);
  begin
    insert into public.modulos_instalacion (slug, activo) values ('terceros', true)
    on conflict (slug) do update set activo = true;
  exception when others then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 23    terceros · no se pudo activar el módulo en la transacción: ' || sqlstate, true);
    return;
  end;

  -- Red de la sección (sin sangría propia): un error que ningún caso captura,
  -- de preparación o de una relectura, deshace lo escrito por la sección y
  -- queda como FALLA del caso en curso (v_caso); los casos que siguen no
  -- corren, pero la simulación sigue con la sección 24
  begin
  delete from public.user_roles where user_id = v_miembro and role like 'prueba-rls-%';
  insert into public.roles (name, permissions) values
    ('prueba-rls-ter-ver', array['app_terceros']),
    ('prueba-rls-ter-edit', array['app_terceros', 'edit_terceros']),
    ('prueba-rls-ter-exp', array['app_terceros', 'edit_terceros', 'exportar_terceros']),
    ('prueba-rls-ter-solo-edit', array['edit_terceros']),
    ('prueba-rls-ter-compras', array['app_compras']),
    ('prueba-rls-ter-pub', array['app_terceros', 'edit_terceros', 'prueba_rls_ter_publicar']);

  -- Números de documento de los casos: la simulación corre también contra
  -- bases con terceros reales, así que ninguno es fijo. Cada uno parte de un
  -- número base y avanza hasta uno que ninguna fila tenga, con cualquier
  -- tipo, y que la simulación no haya tomado antes (rls.docs)
  create or replace function pg_temp.prueba_rls_doc_libre(p_base bigint) returns text language plpgsql as $f$
  declare
    v bigint := p_base;
  begin
    while exists (select 1 from public.terceros t where t.numero_documento = v::text)
          or v::text = any (string_to_array(current_setting('rls.docs', true), ',')) loop
      v := v + 1;
    end loop;
    perform set_config('rls.docs', concat_ws(',', nullif(current_setting('rls.docs', true), ''), v::text), true);
    return v::text;
  end;
  $f$;
  v_doc_f := pg_temp.prueba_rls_doc_libre(1020304);
  v_nit1 := pg_temp.prueba_rls_doc_libre(900123456);
  v_dv1 := public.terceros_dv(v_nit1);
  v_dvmal := (v_dv1 + 1) % 10;
  v_nit1f := regexp_replace(v_nit1, '^(\d{3})(\d{3})(\d{3})$', '\1.\2.\3') || '-' || v_dv1;
  v_nit4 := pg_temp.prueba_rls_doc_libre(800197268);
  v_dv4 := public.terceros_dv(v_nit4);
  v_cc9 := pg_temp.prueba_rls_doc_libre(1020399);
  v_cc_td := pg_temp.prueba_rls_doc_libre(1020314);
  v_nit18 := pg_temp.prueba_rls_doc_libre(900000002);
  v_nit18f := regexp_replace(v_nit18, '^(\d{3})(\d{3})(\d{3})$', '\1.\2.\3') || '-' || public.terceros_dv(v_nit18);
  v_nit20 := pg_temp.prueba_rls_doc_libre(800000001);
  v_diez := pg_temp.prueba_rls_doc_libre(1020304050);
  v_nit27a := pg_temp.prueba_rls_doc_libre(800000003);
  v_nit27b := pg_temp.prueba_rls_doc_libre(800000004);
  v_nit27c := pg_temp.prueba_rls_doc_libre(10203040);
  v_nit27d := pg_temp.prueba_rls_doc_libre(10203041);
  -- NIT de diez cifras con el DV pegado (23.21): nueve cifras más su DV, libre
  v_k := 900200000;
  loop
    v_pegado := v_k::text || public.terceros_dv(v_k::text);
    exit when pg_temp.prueba_rls_doc_libre(v_pegado::bigint) = v_pegado;
    v_k := v_k + 1;
  end loop;
  -- CE con letras (23.8): AB y cinco cifras
  v_ce_k := 12345;
  while exists (select 1 from public.terceros t where t.numero_documento = 'AB' || v_ce_k) loop
    v_ce_k := v_ce_k + 1;
  end loop;
  v_ce := 'AB' || v_ce_k;
  -- Lote de 500 CC consecutivas (23.23): un tramo sin ninguna en la base
  v_lote := 2000000;
  while exists (select 1 from public.terceros t
                 where t.numero_documento ~ '^[0-9]{1,9}$' and t.numero_documento::bigint between v_lote + 1 and v_lote + 500) loop
    v_lote := v_lote + 500;
  end loop;

  -- Permisos que la cuenta miembro ya tiene por un rol de la instalación: los
  -- casos que los niegan salen OMITIDO
  perform set_config('request.jwt.claims', v_jm, true);
  v_real_ver := public.puede_ver_app('terceros');
  v_real_edit := public.has_perm('edit_terceros');
  v_real_exp := public.has_perm('exportar_terceros');
  perform set_config('request.jwt.claims', '', true);

  insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, nombres, apellidos, telefono)
  values (v_f, 'natural', 'cc', v_doc_f, 'Prueba RLS', 'Fijo', '3000000');
  insert into public.terceros_roles (tercero_id, rol, condicion_pago_dias) values (v_f, 'proveedor', 30);
  insert into public.terceros_contactos (id, tercero_id, nombre) values (v_c, v_f, 'Prueba RLS contacto');

  -- Tablas de documentos de prueba con la referencia (obligatoria con
  -- máquina de estados y opcional sin ella)
  create table public.prueba_rls_ter_docs (id uuid primary key default gen_random_uuid(), estado text not null default 'borrador', nota text);
  alter table public.prueba_rls_ter_docs disable row level security;
  grant select, insert, update, delete on public.prueba_rls_ter_docs to authenticated;
  perform public.estados_registrar('prueba_rls_ter_docs', 'public.prueba_rls_ter_docs'::regclass);
  insert into public.estados (entidad, clave, nombre, categoria, inicial, orden) values
    ('prueba_rls_ter_docs', 'borrador', 'Borrador', 'borrador', true, 1),
    ('prueba_rls_ter_docs', 'publicado', 'Publicado', 'hecho', false, 2);
  insert into public.estados_transiciones (entidad, desde, hacia, permiso) values
    ('prueba_rls_ter_docs', 'borrador', 'publicado', 'prueba_rls_ter_publicar');
  perform public.terceros_aplicar_referencia('public.prueba_rls_ter_docs', 'compras');
  create table public.prueba_rls_ter_opc (id uuid primary key default gen_random_uuid(), nota text);
  alter table public.prueba_rls_ter_opc disable row level security;
  grant select, insert, update on public.prueba_rls_ter_opc to authenticated;
  perform public.terceros_aplicar_referencia('public.prueba_rls_ter_opc', 'compras', false);

  -- Funciones temporales de la prueba (pg_temp, se deshacen con todo)
  create function pg_temp.prueba_rls_ter_rol(p_miembro uuid, p_rol text) returns void language plpgsql as $f$
  begin
    perform set_config('request.jwt.claims', '', true);
    delete from public.user_roles where user_id = p_miembro and role like 'prueba-rls-ter-%';
    if p_rol is not null then
      insert into public.user_roles (user_id, role) values (p_miembro, p_rol);
    end if;
  end;
  $f$;

  -- Ejecuta p_sql con la sesión de p_claims (como authenticated) o, con
  -- null, como postgres: una consulta devuelve su primer valor; un insert,
  -- «entró»; un update o un delete, «N filas»; un error, el SQLSTATE con su
  -- pista o el nombre de la restricción
  create function pg_temp.prueba_rls_ter_como(p_claims text, p_sql text) returns text language plpgsql as $f$
  declare
    v text;
    w text;
    c text;
    n bigint;
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims, ''), true);
    if p_claims is not null then
      set local role authenticated;
    end if;
    begin
      if p_sql ~* '^[[:space:]]*(select|with)' then
        execute p_sql into v;
        v := coalesce(v, 'nulo');
      else
        execute p_sql;
        get diagnostics n = row_count;
        v := case when p_sql ~* '^[[:space:]]*insert' then 'entró' else n || ' filas' end;
      end if;
    exception when others then
      -- Solo la pista propia (un identificador): otra de la base, como la de
      -- Supabase en un 42501 por falta de grant, se descarta
      get stacked diagnostics w = pg_exception_hint, c = constraint_name;
      v := rtrim(sqlstate || ' ' || coalesce(substring(w from '^[a-z][a-z0-9_]*$'), c, ''));
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return v;
  end;
  $f$;

  -- 23.3 Con edit_terceros: jurídica con el NIT escrito con puntos y DV, y
  -- con autoría falsa
  v_caso := '23.3';
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, razon_social, created_by, created_at)
          values (%L, ''juridica'', ''nit'', %L, ''Prueba RLS uno'', %L, ''2000-01-01'')', v_t1, v_nit1f, v_otro));
  v := v || coalesce((select ' ' || t.numero_documento || ' DV ' || t.digito_verificacion
                             || case when t.created_by = v_miembro then ' autor el miembro' else ' otro autor' end || ' ' || t.creado_via
                        from public.terceros t where t.id = v_t1), ' sin fila');
  r := r || E'\n' || case when v = 'entró ' || v_nit1 || ' DV ' || v_dv1 || ' autor el miembro manual' then 'OK      ' else 'FALLA   ' end || '23.3  con edit_terceros: jurídica NIT «' || v_nit1f || '» con autoría falsa → entró ' || v_nit1 || ' DV ' || v_dv1 || ' autor el miembro manual · ' || v;
  -- v_t1 lo usan casi todos los casos que siguen, también como postgres: si
  -- el alta de la miembro no entró, se crea aquí con los mismos datos (23.3
  -- ya quedó en FALLA) y, si tampoco entra, se anota en la misma línea
  if not exists (select 1 from public.terceros t where t.id = v_t1) then
    begin
      insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, razon_social)
      values (v_t1, 'juridica', 'nit', v_nit1f, 'Prueba RLS uno');
      r := r || ' · v_t1 creado como postgres para los casos que siguen';
    exception when others then
      get stacked diagnostics w = pg_exception_hint, v_x = constraint_name;
      r := r || ' · v_t1 tampoco entra como postgres: ' || rtrim(sqlstate || ' ' || coalesce(nullif(w, ''), v_x, ''));
    end;
  end if;

  -- 23.4 NIT sin DV (lo calcula), con un DV que no cuadra tras el guion y con
  -- un DV aparte que no cuadra. La relectura va en su propia sentencia: una
  -- subconsulta de la misma expresión que llama a prueba_rls_ter_como usa la
  -- instantánea de antes de la llamada y no ve lo que esta escribió
  v_caso := '23.4';
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, razon_social)
          values (%L, ''juridica'', ''nit'', %L, ''Prueba RLS cuatro'')', v_t4, v_nit4));
  v := v || coalesce((select ' DV ' || t.digito_verificacion from public.terceros t where t.id = v_t4), ' sin fila')
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (naturaleza, tipo_documento, numero_documento, razon_social)
          values (''juridica'', ''nit'', %L, ''Prueba RLS dv'')', v_nit1 || '-' || v_dvmal))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (naturaleza, tipo_documento, numero_documento, digito_verificacion, razon_social)
          values (''juridica'', ''nit'', %L, %s, ''Prueba RLS dv'')', v_nit1, v_dvmal));
  r := r || E'\n' || case when v = 'entró DV ' || v_dv4 || ' / 23514 terceros_dv / 23514 terceros_dv_check' then 'OK      ' else 'FALLA   ' end || '23.4  NIT ' || v_nit4 || ' sin DV; «' || v_nit1 || '-' || v_dvmal || '»; ' || v_nit1 || ' con DV ' || v_dvmal || ' aparte → entró DV ' || v_dv4 || ' / 23514 terceros_dv / 23514 terceros_dv_check · ' || v;

  -- 23.5 terceros_dv con dos ejemplos conocidos y sus casos de borde (solo
  -- el cálculo: no inserta)
  v_caso := '23.5';
  v := public.terceros_dv('900123456') || ' / ' || public.terceros_dv('800197268') || ' / '
       || coalesce(public.terceros_dv('900000002')::text, 'nulo') || ' / ' || coalesce(public.terceros_dv('900000009')::text, 'nulo')
       || ' / ' || coalesce(public.terceros_dv('12A')::text, 'nulo') || ' / ' || coalesce(public.terceros_dv(repeat('1', 16))::text, 'nulo');
  r := r || E'\n' || case when v = '8 / 4 / 1 / 0 / nulo / nulo' then 'OK      ' else 'FALLA   ' end || '23.5  terceros_dv de 900123456, 800197268, 900000002, 900000009, 12A y 16 cifras → 8 / 4 / 1 / 0 / nulo / nulo · ' || v;

  -- 23.6 Seis altas que rechaza un check (se compara el SQLSTATE; el detalle
  -- trae la restricción)
  v_caso := '23.6';
  v := '';
  w := '';
  foreach v_x in array array[
    'insert into public.terceros (naturaleza, tipo_documento, numero_documento, digito_verificacion, nombres) values (''natural'', ''cc'', ''1020305'', 3, ''Prueba RLS'')',
    'insert into public.terceros (naturaleza, tipo_documento, numero_documento, nombres) values (''natural'', ''cc'', ''0123'', ''Prueba RLS'')',
    'insert into public.terceros (naturaleza, tipo_documento, numero_documento, razon_social) values (''juridica'', ''cc'', ''1020306'', ''Prueba RLS'')',
    'insert into public.terceros (naturaleza, tipo_documento, numero_documento, apellidos) values (''natural'', ''cc'', ''1020307'', ''Prueba RLS'')',
    'insert into public.terceros (naturaleza, tipo_documento, numero_documento, razon_social, nombres) values (''juridica'', ''nit'', ''900000002'', ''Prueba RLS'', ''Prueba'')',
    'insert into public.terceros (naturaleza, tipo_documento, numero_documento, razon_social) values (''juridica'', ''nit'', ''90012345A'', ''Prueba RLS'')'] loop
    v_x := pg_temp.prueba_rls_ter_como(v_jm, v_x);
    v := v || ' ' || split_part(v_x, ' ', 1);
    w := w || ' ' || v_x;
  end loop;
  r := r || E'\n' || case when v = ' 23514 23514 23514 23514 23514 23514' then 'OK      ' else 'FALLA   ' end || '23.6  CC con DV, CC 0123, jurídica con CC, natural sin nombres, jurídica con nombres y NIT con letras → 23514 ×6 ·' || w;

  -- 23.7 Documento único también entre archivados; el mismo número con otro tipo entra
  v_caso := '23.7';
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (naturaleza, tipo_documento, numero_documento, razon_social) values (''juridica'', ''nit'', %L, ''Prueba RLS otra'')', v_nit1))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('update public.terceros set archivado_en = now() where id = %L', v_t1))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (naturaleza, tipo_documento, numero_documento, razon_social) values (''juridica'', ''nit'', %L, ''Prueba RLS otra'')', v_nit1))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (naturaleza, tipo_documento, numero_documento, nombres) values (''natural'', ''cc'', %L, ''Prueba RLS cc'')', v_nit1));
  update public.terceros set archivado_en = null where id = v_t1;
  r := r || E'\n' || case when v = '23505 terceros_documento_unico / 1 filas / 23505 terceros_documento_unico / entró' then 'OK      ' else 'FALLA   ' end || '23.7  otro (nit, ' || v_nit1 || '); archivar el primero y volver a crearlo; CC ' || v_nit1 || ' → 23505 / 23505 / entró · ' || v;

  -- 23.8 Normalización: CE con espacios y puntos, correo en mayúsculas, país
  -- nulo y nombres con espacios de más
  v_caso := '23.8';
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, nombres, email, pais)
          values (%L, ''natural'', ''ce'', %L, ''  Ana   María '', %L, null)', v_t8,
         format(' ab %s.%s ', left(v_ce_k::text, 2), substr(v_ce_k::text, 3)), v_correo));
  v := v || coalesce((select ' ' || t.numero_documento
                           || case when t.email = lower(v_correo) then ' correo en minúsculas' else ' correo sin normalizar' end
                           || case when t.pais = (select i.pais from public.instalacion i where i.id = 1) then ' país de la instalación' else ' otro país' end
                           || ' «' || t.nombre || '»'
                      from public.terceros t where t.id = v_t8), ' sin fila');
  r := r || E'\n' || case when v = 'entró ' || v_ce || ' correo en minúsculas país de la instalación «Ana María»' then 'OK      ' else 'FALLA   ' end || '23.8  CE « ab ' || left(v_ce_k::text, 2) || '.' || substr(v_ce_k::text, 3) || ' », correo en mayúsculas, país nulo y «  Ana   María » → ' || v_ce || ' / minúsculas / el de instalacion / «Ana María» · ' || v;

  -- 23.9 Alta con el id del cliente y el mismo insert otra vez: la llave
  -- primaria es la que se comprueba primero
  v_caso := '23.9';
  w := format('insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, nombres)
               values (%L, ''natural'', ''cc'', %L, ''Prueba RLS nueve'')', v_t9, v_cc9);
  v := pg_temp.prueba_rls_ter_como(v_jm, w) || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, w);
  r := r || E'\n' || case when v = 'entró / 23505 terceros_pkey' then 'OK      ' else 'FALLA   ' end || '23.9  alta con id del cliente y el mismo insert repetido → entró / 23505 terceros_pkey · ' || v;

  -- 23.10 Roles con edit_terceros
  v_caso := '23.10';
  v := '';
  w := '';
  foreach v_x in array array[
    format('insert into public.terceros_roles (tercero_id, rol, condicion_pago_dias, moneda) values (%L, ''proveedor'', 30, ''USD'')', v_t1),
    format('insert into public.terceros_roles (tercero_id, rol, condicion_pago_dias) values (%L, ''cliente'', 400)', v_t1),
    format('insert into public.terceros_roles (tercero_id, rol) values (%L, ''socio'')', v_t1),
    format('insert into public.terceros_roles (tercero_id, rol) values (%L, ''proveedor'')', v_t1),
    format('insert into public.terceros_roles (tercero_id, rol, moneda) values (%L, ''cliente'', ''usd'')', v_t1)] loop
    v_x := pg_temp.prueba_rls_ter_como(v_jm, v_x);
    v := v || ' ' || split_part(v_x, ' ', 1);
    w := w || ' ' || v_x;
  end loop;
  r := r || E'\n' || case when v = ' entró 23514 23514 23505 23514' then 'OK      ' else 'FALLA   ' end || '23.10 proveedor 30 USD; plazo 400; rol socio; proveedor repetido; moneda usd → entró / 23514 / 23514 / 23505 / 23514 ·' || w;

  -- 23.11 Rol a demanda: solo el dueño; crea con creado_via regla y deja
  -- historial; sobre un rol que ya está no cambia nada
  v_caso := '23.11';
  v := pg_temp.prueba_rls_ter_como(v_jm, format('select public.terceros_rol_asegurar(%L, ''cliente'')', v_t4));
  -- Como postgres, cada llamada en su subbloque: un error queda en la línea
  -- del caso (sin tercero, la llave lo rechaza) y no corta la sección
  v := v || ' / ' || pg_temp.prueba_rls_ter_como(null, format('select ''hecho'' from public.terceros_rol_asegurar(%L, ''cliente'')', v_t4))
       || ' ' || pg_temp.prueba_rls_ter_como(null, format('select ''hecho'' from public.terceros_rol_asegurar(%L, ''proveedor'')', v_t1));
  v := v || ' / ' || coalesce((select r2.creado_via from public.terceros_roles r2 where r2.tercero_id = v_t4 and r2.rol = 'cliente'), 'sin rol')
       || case when exists (select 1 from public.terceros_cambios c
                             where c.tercero_id = v_t4 and c.entidad = 'rol' and c.entidad_id = 'cliente' and c.operacion = 'insert')
               then ' con historial' else ' sin historial' end
       || ' / ' || case when (select count(*) from public.terceros_roles r2 where r2.tercero_id = v_t1) = 1
                         and exists (select 1 from public.terceros_roles r2 where r2.tercero_id = v_t1 and r2.rol = 'proveedor' and r2.creado_via = 'manual')
                        then 'sin cambio' else 'cambió' end;
  r := r || E'\n' || case when v = '42501 / hecho hecho / regla con historial / sin cambio' then 'OK      ' else 'FALLA   ' end || '23.11 terceros_rol_asegurar como miembro; como postgres sin rol y con rol → 42501 / hecho ×2 / regla con historial / sin cambio · ' || v;

  -- 23.12 Contactos: con edit_terceros crea, cambia y borra; con solo
  -- app_terceros no crea ni borra
  v_caso := '23.12';
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros_contactos (id, tercero_id, nombre) values (%L, %L, ''Prueba RLS contacto dos'')', v_c2, v_t1))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('update public.terceros_contactos set cargo = ''Prueba'' where id = %L', v_c2))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('delete from public.terceros_contactos where id = %L', v_c2));
  if v_real_edit then
    r := r || E'\nOMITIDO 23.12 contactos sin edit_terceros · la cuenta miembro ya tiene edit_terceros por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-ver');
    v := v || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
                'insert into public.terceros_contactos (tercero_id, nombre) values (%L, ''Prueba RLS contacto tres'')', v_t1))
           || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('delete from public.terceros_contactos where id = %L', v_c));
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
    r := r || E'\n' || case when v = 'entró / 1 filas / 1 filas / 42501 / 0 filas' then 'OK      ' else 'FALLA   ' end || '23.12 contacto con edit_terceros: crea, cambia y borra; con app_terceros: crea y borra → entró / 1 filas / 1 filas / 42501 / 0 filas · ' || v;
  end if;

  -- 23.13 Historial: solo lo que cambia, sin autoría del contrato; la API no
  -- lo escribe; un contacto borrado deja una sola fila delete sin datos
  v_caso := '23.13';
  w := pg_temp.prueba_rls_ter_como(v_jm, format('update public.terceros set telefono = ''3222222'' where id = %L', v_t1));
  v := coalesce((select case when c.campos = array['telefono'] and not (c.antes ? 'updated_by') and not (c.despues ? 'updated_by')
                              then 'campos {telefono} sin updated_by' else 'campos ' || c.campos::text end
                   from public.terceros_cambios c
                  where c.tercero_id = v_t1 and c.entidad = 'tercero' and c.operacion = 'update'
                  order by c.id desc limit 1), 'sin fila ' || w)
       -- authenticated no tiene INSERT en terceros_cambios a propósito: se
       -- compara solo el SQLSTATE (la pista del servidor varía)
       || ' / ' || split_part(pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.terceros_cambios (tercero_id, entidad, entidad_id, operacion) values (%L, ''tercero'', %L, ''update'')', v_t1, v_t1)), ' ', 1);
  insert into public.terceros_contactos (id, tercero_id, nombre, email) values (v_c3, v_t1, 'Prueba RLS contacto cuatro', lower(v_correo));
  update public.terceros_contactos set cargo = 'Prueba' where id = v_c3;
  delete from public.terceros_contactos where id = v_c3;
  select count(*), count(*) filter (where c.operacion = 'delete' and c.antes is null and c.despues is null)
    into v_n, v_m from public.terceros_cambios c where c.entidad = 'contacto' and c.entidad_id = v_c3::text;
  v := v || ' / ' || v_n || ' fila ' || case when v_m = 1 then 'delete sin datos' else 'con datos' end;
  r := r || E'\n' || case when v = 'campos {telefono} sin updated_by / 42501 / 1 fila delete sin datos' then 'OK      ' else 'FALLA   ' end || '23.13 historial de un teléfono; insert del miembro; contacto borrado → campos {telefono} sin updated_by / 42501 / 1 fila delete sin datos · ' || v;

  -- 23.14 Borrado: el miembro no borra; el administrador borra uno sin
  -- referencias (supresión del historial y fila en la auditoría) y no uno
  -- referido por un documento
  v_caso := '23.14';
  insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, nombres, telefono)
  values (v_td, 'natural', 'cc', v_cc_td, 'Prueba RLS borrar', '3000001');
  insert into public.terceros_roles (tercero_id, rol) values (v_td, 'cliente');
  insert into public.terceros_contactos (tercero_id, nombre) values (v_td, 'Prueba RLS contacto borrar');
  update public.terceros set telefono = '3000002' where id = v_td;
  insert into public.prueba_rls_ter_docs (id, tercero_id) values (v_d1, v_t1);
  v := pg_temp.prueba_rls_ter_como(v_jm, format('delete from public.terceros where id = %L', v_t8))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_ja, format('delete from public.terceros where id = %L', v_td));
  select count(*), count(*) filter (where c.operacion = 'delete' and c.entidad = 'tercero' and c.antes is null and c.despues is null)
    into v_n, v_m from public.terceros_cambios c where c.tercero_id = v_td;
  v := v || ' ' || v_n || ' en historial' || case when v_m = 1 then ' sin datos' else ' con datos' end
       || case when exists (select 1 from public.audit_log a where a.action = 'terceros.delete' and a.entity_id = v_td::text)
               then ' con auditoría' else ' sin auditoría' end
       || ' / ' || pg_temp.prueba_rls_ter_como(v_ja, format('delete from public.terceros where id = %L', v_t1));
  r := r || E'\n' || case when v = '0 filas / 1 filas 1 en historial sin datos con auditoría / 23503 prueba_rls_ter_docs_tercero_id_fkey' then 'OK      ' else 'FALLA   ' end || '23.14 miembro con edit_terceros borra; admin borra uno sin referencias y uno referido → 0 filas / 1 filas, una fila delete sin datos y auditoría / 23503 · ' || v;

  -- 23.15 Copias: en el alta ignora las del cliente; un tercero archivado no
  -- entra; renombrar no cambia la copia; tercero_nombre nulo la refresca; en
  -- la opcional, sin tercero las copias son nulas
  v_caso := '23.15';
  w := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.prueba_rls_ter_docs (id, tercero_id, tercero_nombre, tercero_numero_documento, tercero_dv)
          values (%L, %L, ''Falso'', ''1'', 1)', v_da, v_t4));
  v := case when w = 'entró' and (select d.tercero_nombre = 'Prueba RLS cuatro' and d.tercero_numero_documento = v_nit4
                                         and d.tercero_dv = v_dv4
                                    from public.prueba_rls_ter_docs d where d.id = v_da)
            then 'copias reales' else w end;
  update public.terceros set archivado_en = now() where id = v_t9;
  v := v || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.prueba_rls_ter_docs (tercero_id) values (%L)', v_t9));
  update public.terceros set archivado_en = null where id = v_t9;
  update public.terceros set razon_social = 'Prueba RLS cuatro renombrado' where id = v_t4;
  v := v || ' / ' || case when (select d.tercero_nombre from public.prueba_rls_ter_docs d where d.id = v_da) = 'Prueba RLS cuatro'
                          then 'la copia no cambia' else 'la copia cambió' end;
  w := pg_temp.prueba_rls_ter_como(v_jm, format('update public.prueba_rls_ter_docs set tercero_nombre = null where id = %L', v_da));
  v := v || ' / ' || case when w = '1 filas'
                               and (select d.tercero_nombre from public.prueba_rls_ter_docs d where d.id = v_da) = 'Prueba RLS cuatro renombrado'
                          then 'copia refrescada' else w end;
  w := pg_temp.prueba_rls_ter_como(v_jm, format(
         'insert into public.prueba_rls_ter_opc (id, tercero_nombre, tercero_tipo_documento) values (%L, ''Falso'', ''cc'')', v_db));
  v := v || ' / ' || w || case when (select d.tercero_id is null and d.tercero_nombre is null and d.tercero_tipo_documento is null
                                            and d.tercero_numero_documento is null and d.tercero_dv is null
                                       from public.prueba_rls_ter_opc d where d.id = v_db) then ' con las copias nulas' else ' con copias' end;
  w := pg_temp.prueba_rls_ter_como(v_jm, format('insert into public.prueba_rls_ter_opc (tercero_id) values (%L)', v_t4));
  v := v || ' / ' || case when w = 'entró' and exists (select 1 from public.prueba_rls_ter_opc d
                                                       where d.tercero_id = v_t4 and d.tercero_nombre = 'Prueba RLS cuatro renombrado'
                                                         and d.tercero_numero_documento = v_nit4)
                          then 'copias reales' else w end;
  r := r || E'\n' || case when v = 'copias reales / 23514 terceros_archivado / la copia no cambia / copia refrescada / entró con las copias nulas / copias reales' then 'OK      ' else 'FALLA   ' end || '23.15 copias falsas en el alta; tercero archivado; renombrar; tercero_nombre nulo; opcional sin tercero y con tercero → reales / 23514 terceros_archivado / no cambia / refrescada / nulas / reales · ' || v;

  -- 23.16 Con solo app_compras (fila compras activa en la transacción, como
  -- 19.15 con inventario): lee terceros, contactos y roles, no el historial
  v_caso := '23.16';
  if v_real_ver then
    r := r || E'\nOMITIDO 23.16 lector desde compras · la cuenta miembro ya ve Terceros por un rol de la instalación';
  else
    begin
      insert into public.modulos_instalacion (slug, activo) values ('compras', true)
      on conflict (slug) do update set activo = true;
      v := '';
    exception when others then v := sqlstate;
    end;
    if v <> '' then
      r := r || E'\nOMITIDO 23.16 lector desde compras · no se pudo activar compras en la transacción: ' || v;
    else
      perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-compras');
      v := case when pg_temp.prueba_rls_ter_como(v_jm, 'select count(*) from public.terceros') ~ '^[1-9][0-9]*$'
                     and pg_temp.prueba_rls_ter_como(v_jm, 'select count(*) from public.terceros_contactos') ~ '^[1-9][0-9]*$'
                     and pg_temp.prueba_rls_ter_como(v_jm, 'select count(*) from public.terceros_roles') ~ '^[1-9][0-9]*$'
                then 'lee ×3' else 'no lee' end
           || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, 'select count(*) from public.terceros_cambios') || ' filas';
      update public.modulos_instalacion set activo = false where slug = 'compras';
      perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
      r := r || E'\n' || case when v = 'lee ×3 / 0 filas' then 'OK      ' else 'FALLA   ' end || '23.16 miembro con solo app_compras lee terceros, contactos, roles e historial → lee ×3 / 0 filas · ' || v;
    end if;
  end if;

  -- 23.17 Módulo inactivo: con los tres permisos no lee ni inserta
  v_caso := '23.17';
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-exp');
  begin
    update public.modulos_instalacion set activo = false where slug = 'terceros';
    v := '';
  exception when others then v := sqlstate;
  end;
  if v <> '' then
    r := r || E'\nOMITIDO 23.17 módulo inactivo · no se pudo desactivar terceros en la transacción: ' || v;
  else
    v := pg_temp.prueba_rls_ter_como(v_jm, 'select count(*) from public.terceros') || ' filas / '
         || pg_temp.prueba_rls_ter_como(v_jm,
           'insert into public.terceros (naturaleza, tipo_documento, numero_documento, nombres) values (''natural'', ''cc'', ''1020317'', ''Prueba RLS'')');
    update public.modulos_instalacion set activo = true where slug = 'terceros';
    r := r || E'\n' || case when v = '0 filas / 42501' then 'OK      ' else 'FALLA   ' end || '23.17 módulo inactivo: miembro con los tres permisos lee e inserta → 0 filas / 42501 · ' || v;
  end if;

  -- 23.18 Importación simulada: un NIT nuevo sin DV, uno existente con otro
  -- teléfono y una CC con letras; nada queda escrito
  v_caso := '23.18';
  w := jsonb_build_array(
         jsonb_build_object('fila', 1, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'numero_documento', v_nit18,
                            'razon_social', 'Prueba RLS importada', 'email', v_correo,
                            'roles', jsonb_build_object('proveedor', '{}'::jsonb)),
         jsonb_build_object('fila', 2, 'tipo_documento', 'nit', 'numero_documento', v_nit1, 'telefono', '3111111'),
         jsonb_build_object('fila', 3, 'naturaleza', 'natural', 'tipo_documento', 'cc', 'numero_documento', '12AB3', 'nombres', 'Prueba RLS'))::text;
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select (x ->> ''crear'') || '' crear / '' || (x ->> ''actualizar'') || '' actualizar / '' || (x ->> ''error'') || '' error''
            from public.terceros_importar(%L::jsonb, true) x', w));
  v := v || case when not exists (select 1 from public.terceros t where t.numero_documento = v_nit18)
                      and (select t.telefono from public.terceros t where t.id = v_t1) = '3222222'
                 then ' y nada escrito' else ' y escribió' end;
  r := r || E'\n' || case when v = '1 crear / 1 actualizar / 1 error y nada escrito' then 'OK      ' else 'FALLA   ' end || '23.18 importar simulado: NIT nuevo, existente con otro teléfono, CC con letras → 1 crear / 1 actualizar / 1 error y nada escrito · ' || v;

  -- 23.19 La misma importación sin simular; luego las válidas con el número
  -- escrito con puntos y guion y el correo en mayúsculas: sin cambio y sin
  -- historial nuevo
  v_caso := '23.19';
  select count(*) into v_k from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.importar';
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select (x ->> ''crear'') || '' crear / '' || (x ->> ''actualizar'') || '' actualizar / '' || (x ->> ''error'') || '' error''
            from public.terceros_importar(%L::jsonb, false) x', w));
  v := v || case when exists (select 1 from public.terceros t
                               join public.terceros_roles r2 on r2.tercero_id = t.id and r2.rol = 'proveedor' and r2.creado_via = 'importacion'
                              where t.tipo_documento = 'nit' and t.numero_documento = v_nit18 and t.creado_via = 'importacion')
                 then ' importacion en tercero y rol' else ' sin creado_via importacion' end
       || ' ' || ((select count(*) from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.importar') - v_k) || ' en auditoría';
  select count(*) into v_n from public.terceros_cambios c
   where c.tercero_id in (v_t1, (select t.id from public.terceros t where t.tipo_documento = 'nit' and t.numero_documento = v_nit18));
  w := jsonb_build_array(
         jsonb_build_object('fila', 1, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'numero_documento', v_nit18f,
                            'razon_social', 'Prueba RLS importada', 'email', v_correo,
                            'roles', jsonb_build_object('proveedor', '{}'::jsonb)),
         jsonb_build_object('fila', 2, 'tipo_documento', 'NIT', 'numero_documento', v_nit1f, 'telefono', ' 3111111 '))::text;
  v := v || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'select ''sin_cambio '' || (x ->> ''sin_cambio'') from public.terceros_importar(%L::jsonb, false) x', w));
  select count(*) into v_m from public.terceros_cambios c
   where c.tercero_id in (v_t1, (select t.id from public.terceros t where t.tipo_documento = 'nit' and t.numero_documento = v_nit18));
  v := v || case when v_m = v_n then ' sin historial nuevo' else ' con ' || (v_m - v_n) || ' filas de historial nuevas' end;
  r := r || E'\n' || case when v = '1 crear / 1 actualizar / 1 error importacion en tercero y rol 1 en auditoría / sin_cambio 2 sin historial nuevo' then 'OK      ' else 'FALLA   ' end || '23.19 importar sin simular y reimportar normalizado → creado_via importacion en tercero y rol, una fila terceros.importar / sin_cambio 2 sin historial nuevo · ' || v;

  -- 23.20 Repetidos en el lote (el mismo NIT escrito de dos formas) y una
  -- fila sin número: las tres con error y nada escrito
  v_caso := '23.20';
  select count(*) into v_n from public.terceros;
  w := jsonb_build_array(
         jsonb_build_object('fila', 1, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'numero_documento', regexp_replace(v_nit20, '^(\d{3})(\d{3})(\d{3})$', '\1.\2.\3'), 'razon_social', 'Prueba RLS a'),
         jsonb_build_object('fila', 2, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'numero_documento', v_nit20, 'razon_social', 'Prueba RLS b'),
         jsonb_build_object('fila', 3, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'razon_social', 'Prueba RLS c'))::text;
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select (x ->> ''crear'') || '' crear / '' || (x ->> ''error'') || '' error'' from public.terceros_importar(%L::jsonb, false) x', w));
  v := v || case when (select count(*) from public.terceros) = v_n then ' y nada escrito' else ' y escribió' end;
  r := r || E'\n' || case when v = '0 crear / 3 error y nada escrito' then 'OK      ' else 'FALLA   ' end || '23.20 lote con el mismo NIT dos veces y una fila sin número → 0 crear / 3 error y nada escrito · ' || v;

  -- 23.21 Avisos: CC con el número de un NIT que existe; NIT de diez cifras
  -- con el DV pegado (se escribe tal cual); NIT de diez cifras que empieza
  -- por 1 (sin aviso)
  v_caso := '23.21';
  w := jsonb_build_array(
         jsonb_build_object('fila', 1, 'naturaleza', 'natural', 'tipo_documento', 'cc', 'numero_documento', v_nit4, 'nombres', 'Prueba RLS'),
         jsonb_build_object('fila', 2, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'numero_documento', v_pegado, 'razon_social', 'Prueba RLS pegado'),
         jsonb_build_object('fila', 3, 'naturaleza', 'juridica', 'tipo_documento', 'nit', 'numero_documento', v_diez, 'razon_social', 'Prueba RLS diez'))::text;
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select string_agg((f ->> ''accion'') || coalesce('' '' || (select string_agg(a ->> ''pista'', '','') from jsonb_array_elements(f -> ''avisos'') a), ''''),
                            '' / '' order by (f ->> ''fila'')::int)
            from public.terceros_importar(%L::jsonb, false) x, jsonb_array_elements(x -> ''filas'') f', w));
  v := v || case when exists (select 1 from public.terceros t where t.tipo_documento = 'nit' and t.numero_documento = v_pegado
                                and t.digito_verificacion = public.terceros_dv(v_pegado))
                 then ' / escrito tal cual' else ' / separado o ausente' end;
  r := r || E'\n' || case when v = 'crear terceros_mismo_numero / crear terceros_dv_pegado / crear / escrito tal cual' then 'OK      ' else 'FALLA   ' end || '23.21 CC con número de un NIT (' || v_nit4 || '); NIT ' || v_pegado || '; NIT ' || v_diez || ' →crear con aviso terceros_mismo_numero / crear con aviso terceros_dv_pegado y sin separar / crear · ' || v;

  -- 23.22 Importar sin edit_terceros y un lote de 501 filas
  v_caso := '23.22';
  if v_real_edit then
    r := r || E'\nOMITIDO 23.22 importar sin edit_terceros · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-ver');
    v := pg_temp.prueba_rls_ter_como(v_jm, 'select public.terceros_importar(''[]''::jsonb, true)::text');
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
    v := v || ' / ' || pg_temp.prueba_rls_ter_como(v_jm,
           'select public.terceros_importar((select jsonb_agg(jsonb_build_object(''fila'', g)) from generate_series(1, 501) g), true)::text');
    r := r || E'\n' || case when v = '42501 terceros_importar / 22023 terceros_importar_lote' then 'OK      ' else 'FALLA   ' end || '23.22 importar sin edit_terceros y 501 filas → 42501 terceros_importar / 22023 terceros_importar_lote · ' || v;
  end if;

  -- 23.23 Lote de 500 filas nuevas con rol, simulado como el miembro: tiene
  -- que caber holgado en el statement_timeout del rol authenticated
  v_caso := '23.23';
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
  select coalesce((select substr(o, char_length('statement_timeout=') + 1)
                     from pg_catalog.pg_roles x, unnest(x.rolconfig) o
                    where x.rolname = 'authenticated' and o like 'statement_timeout=%'), 'sin tope')
    into v_tope;
  v_t0 := clock_timestamp();
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select ''terminó '' || (x ->> ''crear'')
            from public.terceros_importar((select jsonb_agg(jsonb_build_object(
                   ''fila'', g, ''naturaleza'', ''natural'', ''tipo_documento'', ''cc'', ''numero_documento'', (%s + g)::text,
                   ''nombres'', ''Prueba RLS lote '' || g, ''telefono'', ''3000000'',
                   ''roles'', jsonb_build_object(''cliente'', jsonb_build_object(''condicion_pago_dias'', 30))))
                 from generate_series(1, 500) g), true) x', v_lote));
  v_ms := (extract(epoch from clock_timestamp() - v_t0) * 1000)::int;
  r := r || E'\n' || case when v = 'terminó 500' and v_ms < 6000 then 'OK      ' else 'FALLA   ' end || '23.23 lote de 500 filas simulado en menos de 6 s → terminó 500 · ' || v || ' en ' || v_ms || ' ms (statement_timeout de authenticated: ' || v_tope || ')';

  -- 23.24 Exportar: sin exportar_terceros se niega y no deja fila; con él,
  -- {total, filas} con los roles y una fila terceros.exportar
  v_caso := '23.24';
  if v_real_exp then
    r := r || E'\nOMITIDO 23.24 exportar sin exportar_terceros · la cuenta miembro ya lo tiene por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-ver');
    select count(*) into v_k from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.exportar';
    v := pg_temp.prueba_rls_ter_como(v_jm, 'select public.terceros_exportar()::text');
    v := v || ' ' || ((select count(*) from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.exportar') - v_k);
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-exp');
    w := pg_temp.prueba_rls_ter_como(v_jm,
           'select (x ->> ''total'') || case when (x ->> ''total'')::int = jsonb_array_length(x -> ''filas'')
                                              and jsonb_typeof(x -> ''filas'' -> 0 -> ''roles'') = ''array'' then '' con roles'' else '' sin roles'' end
              from public.terceros_exportar() x');
    v := v || ' / ' || case when w ~ '^[1-9][0-9]* con roles$' then 'total con roles' else w end
         || ' ' || ((select count(*) from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.exportar') - v_k);
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
    r := r || E'\n' || case when v = '42501 terceros_exportar 0 / total con roles 1' then 'OK      ' else 'FALLA   ' end || '23.24 exportar con app_terceros sin exportar_terceros; con el permiso → 42501 y ninguna fila / {total, filas} con roles y una fila terceros.exportar · ' || v;
  end if;

  -- 23.25 Anónimo: sin lectura ni EXECUTE; y los privilegios efectivos de
  -- cada función terceros_% según el diseño (4.1)
  v_caso := '23.25';
  v_n := 0;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  foreach v_x in array array['select count(*) from public.terceros', 'select count(*) from public.terceros_roles',
                             'select count(*) from public.terceros_contactos', 'select count(*) from public.terceros_cambios',
                             'select count(*) from public.terceros_buscar()', 'select public.terceros_importar(''[]''::jsonb, true)',
                             'select public.terceros_exportar()', 'select public.terceros_puede_leer()',
                             'select public.terceros_dv(''900123456'')', 'select public.terceros_normalizar_numero(''cc'', ''1'')'] loop
    begin
      execute v_x;
      v_n := v_n + 1;
    exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
    end;
  end loop;
  reset role;
  v := v_n || ' sin 42501';
  select string_agg(x.motivo, ', ' order by x.motivo) into w
    from (select p.oid::regprocedure::text || ' con PUBLIC' as motivo
            from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'terceros\_%'
             and exists (select 1 from pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
                          where a.grantee = 0 and a.privilege_type = 'EXECUTE')
          union all
          select p.oid::regprocedure::text || ' de anon'
            from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'terceros\_%' and has_function_privilege('anon', p.oid, 'execute')
          union all
          select f || ' sin authenticated'
            from unnest(array['public.terceros_buscar(text,text,text,text,boolean,integer,integer)', 'public.terceros_importar(jsonb,boolean)',
                              'public.terceros_exportar(text,text,text,boolean)', 'public.terceros_puede_leer()',
                              'public.terceros_dv(text)', 'public.terceros_normalizar_numero(text,text)']) f
           where not has_function_privilege('authenticated', f, 'execute')
          union all
          select f || ' sin service_role'
            from unnest(array['public.terceros_dv(text)', 'public.terceros_normalizar_numero(text,text)']) f
           where not has_function_privilege('service_role', f, 'execute')
          union all
          select f || ' de ' || g
            from unnest(array['public.terceros_aplicar_referencia(regclass,text,boolean)', 'public.terceros_rol_asegurar(uuid,text)',
                              'public.terceros_preparar()', 'public.terceros_contacto_preparar()', 'public.terceros_registrar_cambio()',
                              'public.terceros_referencia_preparar()']) f
           cross join unnest(array['authenticated', 'service_role']) g
           where has_function_privilege(g, f, 'execute')) x;
  v := v || ' / ' || coalesce(w, 'privilegios como el diseño');
  r := r || E'\n' || case when v = '0 sin 42501 / privilegios como el diseño' then 'OK      ' else 'FALLA   ' end || '23.25 anon lee las cuatro tablas y ejecuta las funciones; privilegios efectivos de cada función terceros_% → 0 sin 42501 / como el diseño · ' || v;

  -- 23.26 Con solo edit_terceros (sin lectura): no crea tercero, contacto ni rol
  v_caso := '23.26';
  if v_real_ver then
    r := r || E'\nOMITIDO 23.26 edit_terceros sin lectura · la cuenta miembro ya ve Terceros por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-solo-edit');
    select count(*) into v_n from public.terceros;
    select count(*) into v_m from public.terceros_contactos;
    select count(*) into v_k from public.terceros_roles;
    v := pg_temp.prueba_rls_ter_como(v_jm,
           'insert into public.terceros (naturaleza, tipo_documento, numero_documento, nombres) values (''natural'', ''cc'', ''1020326'', ''Prueba RLS'')')
         || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
           'insert into public.terceros_contactos (tercero_id, nombre) values (%L, ''Prueba RLS contacto'')', v_t1))
         || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
           'insert into public.terceros_roles (tercero_id, rol) values (%L, ''cliente'')', v_t1));
    v := v || case when (select count(*) from public.terceros) = v_n and (select count(*) from public.terceros_contactos) = v_m
                        and (select count(*) from public.terceros_roles) = v_k then ' y nada escrito' else ' y escribió' end;
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
    r := r || E'\n' || case when v = '42501 / 42501 / 42501 y nada escrito' then 'OK      ' else 'FALLA   ' end || '23.26 miembro con solo edit_terceros crea un tercero, un contacto y un rol → 42501 ×3 y nada escrito · ' || v;
  end if;

  -- 23.30 Búsqueda: el NIT como lo muestra formatearDocumento; un término de
  -- solo separadores o de espacios es como sin término
  v_caso := '23.30';
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-ver');
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select case when exists (select 1 from public.terceros_buscar(%L) b where (b.fila).id = %L)
                      then ''encuentra'' else ''no encuentra'' end', v_nit1f, v_t1))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm,
         'select case when (select b.total from public.terceros_buscar(''.-'') b limit 1)
                           is not distinct from (select b.total from public.terceros_buscar() b limit 1) then ''igual'' else ''distinto'' end')
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm,
         'select case when (select b.total from public.terceros_buscar(''  '') b limit 1)
                           is not distinct from (select b.total from public.terceros_buscar() b limit 1) then ''igual'' else ''distinto'' end');
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
  r := r || E'\n' || case when v = 'encuentra / igual / igual' then 'OK      ' else 'FALLA   ' end || '23.30 terceros_buscar con «' || v_nit1f || '», «.-» y «  » → encuentra el NIT ' || v_nit1 || ' / igual que sin término ×2 · ' || v;

  -- 23.27 Corregir el documento de un tercero referido: el DV leído no
  -- estorba, la copia del documento conserva el anterior y el historial
  -- lleva lo cambiado
  v_caso := '23.27';
  insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, razon_social)
  values (v_ta, 'juridica', 'nit', v_nit27a, 'Prueba RLS veintisiete a');
  insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, nombres)
  values (v_tb, 'natural', 'nit', v_nit27c, 'Prueba RLS veintisiete b');
  insert into public.prueba_rls_ter_docs (tercero_id) values (v_ta), (v_tb);
  v := pg_temp.prueba_rls_ter_como(v_jm, format(
         'update public.terceros set numero_documento = %L, digito_verificacion = %s where id = %L',
         v_nit27b, (select t.digito_verificacion from public.terceros t where t.id = v_ta), v_ta));
  v := v || case when (select t.digito_verificacion from public.terceros t where t.id = v_ta) = public.terceros_dv(v_nit27b)
                 then ' DV recalculado' else ' DV viejo' end
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'update public.terceros set tipo_documento = ''cc'', digito_verificacion = %s where id = %L', public.terceros_dv(v_nit27c), v_tb));
  v := v || case when (select t.digito_verificacion from public.terceros t where t.id = v_tb) is null then ' DV nulo' else ' con DV' end
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format(
         'update public.terceros set tipo_documento = ''nit'', numero_documento = %L where id = %L', v_nit27d, v_tb));
  v := v || case when (select count(*) from public.prueba_rls_ter_docs d
                        where (d.tercero_id = v_ta and d.tercero_numero_documento = v_nit27a and d.tercero_tipo_documento = 'nit')
                           or (d.tercero_id = v_tb and d.tercero_numero_documento = v_nit27c and d.tercero_tipo_documento = 'nit'
                               and d.tercero_dv = public.terceros_dv(v_nit27c))) = 2
                 then ' / copias intactas' else ' / copias cambiadas' end
       || case when exists (select 1 from public.terceros_cambios c where c.tercero_id = v_ta and c.operacion = 'update'
                             and c.campos @> array['numero_documento', 'digito_verificacion'])
                    and (select count(*) from public.terceros_cambios c where c.tercero_id = v_tb and c.operacion = 'update'
                          and 'tipo_documento' = any (c.campos)) = 2
               then ' / historial con lo cambiado' else ' / historial incompleto' end;
  r := r || E'\n' || case when v = '1 filas DV recalculado / 1 filas DV nulo / 1 filas / copias intactas / historial con lo cambiado' then 'OK      ' else 'FALLA   ' end || '23.27 tercero referido: número de un NIT con el DV leído; de NIT a CC con el DV leído; tipo y número a la vez → 1 fila con DV recalculado / DV nulo / 1 fila; copias intactas e historial · ' || v;

  -- 23.28 Copia cerrada fuera de borrador: el miembro publica con
  -- aplicar_transicion; refrescar o cambiar de tercero se niega, otra
  -- columna cambia y la copia sigue igual
  v_caso := '23.28';
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-pub');
  insert into public.prueba_rls_ter_docs (id, tercero_id) values (v_d28, v_t1);
  w := pg_temp.prueba_rls_ter_como(v_jm, format(
         'select ''transición'' from public.aplicar_transicion(''prueba_rls_ter_docs'', %L, ''borrador'', ''publicado'')', v_d28));
  v := coalesce((select d.estado from public.prueba_rls_ter_docs d where d.id = v_d28), 'sin fila')
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('update public.prueba_rls_ter_docs set tercero_nombre = null where id = %L', v_d28))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('update public.prueba_rls_ter_docs set tercero_id = %L where id = %L', v_t4, v_d28))
       || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('update public.prueba_rls_ter_docs set nota = ''Prueba'' where id = %L', v_d28));
  v := v || case when (select d.tercero_id = v_t1 and d.tercero_nombre = 'Prueba RLS uno' and d.tercero_numero_documento = v_nit1
                       from public.prueba_rls_ter_docs d where d.id = v_d28) then ' copia intacta' else ' copia cambiada' end;
  perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
  r := r || E'\n' || case when v = 'publicado / 42501 terceros_referencia_cerrada / 42501 terceros_referencia_cerrada / 1 filas copia intacta' then 'OK      ' else 'FALLA   ' end || '23.28 documento publicado: tercero_nombre nulo; otro tercero_id; otra columna → 42501 terceros_referencia_cerrada ×2 / 1 fila con la copia intacta · ' || v || ' (transición: ' || w || ')';

  -- 23.29 Freno de la auditoría (02b y 02d): con el tope de 300 lleno, la
  -- importación y la exportación siguen dejando su fila
  v_caso := '23.29';
  if to_regprocedure('public.audit_log_freno()') is null then
    r := r || E'\nOMITIDO 23.29 freno de la auditoría · falta 02b-auditoria-freno.sql';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-exp');
    delete from public.api_rate_limits where clave = 'audit:' || v_miembro::text;
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      for i in 1..300 loop
        insert into public.audit_log (user_id, action) values (v_miembro, 'prueba.freno.terceros');
      end loop;
      v := 'lleno';
    exception when others then v := sqlstate;
    end;
    reset role;
    v := v || ' ' || pg_temp.prueba_rls_ter_como(v_jm, format(
                       'insert into public.audit_log (user_id, action) values (%L, ''prueba.freno.terceros'')', v_miembro));
    select count(*) into v_n from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.importar';
    select count(*) into v_m from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.exportar';
    v := v || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, 'select ''importó'' from public.terceros_importar(''[]''::jsonb, false)')
         || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, 'select ''exportó'' from public.terceros_exportar(p_q => ''prueba-rls-sin-resultados'')');
    v := v || ' / ' || ((select count(*) from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.importar') - v_n)
         || ' ' || ((select count(*) from public.audit_log a where a.user_id = v_miembro and a.action = 'terceros.exportar') - v_m);
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-edit');
    r := r || E'\n' || case when v = 'lleno 42501 auditoria_limite / importó / exportó / 1 1' then 'OK      ' else 'FALLA   ' end || '23.29 tope de auditoría lleno: la 301, importar y exportar → 42501 auditoria_limite / importó / exportó / una fila de cada una · ' || v;
  end if;

  -- 23.2 Con app_terceros: lee las cuatro tablas, no crea ni cambia
  v_caso := '23.2';
  if v_real_edit then
    r := r || E'\nOMITIDO 23.2  solo lectura · la cuenta miembro ya tiene edit_terceros por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, 'prueba-rls-ter-ver');
    v_n := 0;
    foreach v_x in array array['terceros', 'terceros_roles', 'terceros_contactos', 'terceros_cambios'] loop
      if pg_temp.prueba_rls_ter_como(v_jm, format('select count(*) from public.%I', v_x)) ~ '^[1-9][0-9]*$' then
        v_n := v_n + 1;
      end if;
    end loop;
    v := 'lee ×' || v_n
         || ' / ' || pg_temp.prueba_rls_ter_como(v_jm,
           'insert into public.terceros (naturaleza, tipo_documento, numero_documento, nombres) values (''natural'', ''cc'', ''1020302'', ''Prueba RLS'')')
         || ' / ' || pg_temp.prueba_rls_ter_como(v_jm, format('update public.terceros set telefono = ''3000009'' where id = %L', v_f));
    r := r || E'\n' || case when v = 'lee ×4 / 42501 / 0 filas' then 'OK      ' else 'FALLA   ' end || '23.2  con app_terceros: lee las cuatro tablas, inserta un tercero y cambia un teléfono → lee ×4 / 42501 / 0 filas · ' || v;
  end if;

  -- 23.1 Solo miembro (sin roles de prueba), con el módulo activo y filas en
  -- todo: no lee las cuatro tablas ni crea
  v_caso := '23.1';
  if v_real_ver then
    r := r || E'\nOMITIDO 23.1  solo miembro · la cuenta miembro ya ve Terceros por un rol de la instalación';
  else
    perform pg_temp.prueba_rls_ter_rol(v_miembro, null);
    v_n := 0;
    foreach v_x in array array['terceros', 'terceros_roles', 'terceros_contactos', 'terceros_cambios'] loop
      w := pg_temp.prueba_rls_ter_como(v_jm, format('select count(*) from public.%I', v_x));
      v_n := v_n + case when w ~ '^[0-9]+$' then w::int else 1000 end;
    end loop;
    v := v_n || ' filas / ' || pg_temp.prueba_rls_ter_como(v_jm,
           'insert into public.terceros (naturaleza, tipo_documento, numero_documento, nombres) values (''natural'', ''cc'', ''1020301'', ''Prueba RLS'')');
    r := r || E'\n' || case when v = '0 filas / 42501' then 'OK      ' else 'FALLA   ' end || '23.1  solo miembro lee las cuatro tablas e inserta un tercero → 0 filas / 42501 · ' || v;
  end if;

  perform pg_temp.prueba_rls_ter_rol(v_miembro, null);
  exception when others then
    get stacked diagnostics v_x = message_text, w = pg_exception_context;
    r := r || E'\nFALLA   ' || rpad(v_caso, 6) || 'error sin capturar; la sección 23 se corta aquí y los casos que siguen no corren · '
         || sqlstate || ' ' || v_x || ' · ' || replace(w, E'\n', ' ← ');
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ 24) Compras: órdenes, aprobación, recepciones y puente con Existencias ============
-- 29-compras.sql con productos, terceros y compras activos en la
-- transacción (se deshace); Existencias inactivo en los casos base y activo
-- en los del puente (24.20 a 24.27, 24.39, 24.40, 24.44 y 24.45), que salen OMITIDO si
-- falta 24b-inventario-externa.sql o 29b-compras-inventario.sql. Roles de
-- prueba prueba-rls-com-ver (app_compras), -edit (más edit_compras), -apr
-- (más aprobar_compras), -rec (app_compras y recibir_compras), -inv
-- (app_inventario y publicar_inventario), -pub (solo publicar_inventario) y
-- -solo-apr (solo aprobar_compras), que se asignan y quitan a la cuenta
-- miembro como postgres entre casos. Membresías controladas: al empezar se
-- borran de user_roles las filas de toda cuenta que no sea la miembro ni la
-- admin de prueba, y los roles que no son de prueba pierden los permisos de
-- Compras y de Existencias; así compras_aprobadores() solo ve lo que arma
-- cada caso. Todo lo que emite, aprueba, publica o anula va por RPC como la
-- cuenta miembro o la admin (pg_temp.prueba_rls_com_accion y _rec, con la
-- huella leída antes por la misma sesión), nunca como postgres. Tras cada
-- publicación o anulación, las comprobaciones 54 y 55 y, con Existencias,
-- la 36, la 37 y los datos de la 58 tienen que dar cero
-- (pg_temp.prueba_rls_com_cuadre). Las relecturas van en su propia
-- sentencia. 24.2 y 24.1 van al final, con filas en todo.
do $$
declare
  r text := '';
  v text;
  w text;
  v_x text;
  v_23a text := '';
  v_cuadre text;
  v_cero text;
  v_num text;
  v_h text;
  v_tope text;
  v_n int;
  v_m int;
  v_ms int;
  v_ms2 int;
  i int;
  v_miembro uuid := nullif(current_setting('rls.miembro'), '')::uuid;
  v_admin uuid := nullif(current_setting('rls.admin'), '')::uuid;
  v_jm text;
  v_ja text;
  v_hoy date;
  v_moneda text;
  v_otra text;
  v_inv boolean;
  v_puente boolean;
  v_t0 timestamptz;
  v_t uuid := gen_random_uuid();
  v_t2 uuid := gen_random_uuid();
  v_ta uuid := gen_random_uuid();
  v_p1 uuid := gen_random_uuid();
  v_pc uuid := gen_random_uuid();
  v_pk uuid := gen_random_uuid();
  v_pl uuid := gen_random_uuid();
  v_ps uuid := gen_random_uuid();
  v_pv uuid := gen_random_uuid();
  v_pn uuid := gen_random_uuid();
  v_pa uuid := gen_random_uuid();
  v_ph uuid := gen_random_uuid();
  v_b uuid;
  v_l uuid;
  v_l2 uuid;
  v_d uuid;
  v_e uuid;
  v_o3 uuid := gen_random_uuid();
  v_o5 uuid;
  v_o7 uuid;
  v_o8 uuid;
  v_o9 uuid;
  v_o10 uuid;
  v_o11a uuid;
  v_o11b uuid;
  v_e1 uuid;
  v_e2 uuid;
  v_e3 uuid;
  v_e4 uuid;
  v_e5 uuid;
  v_e6 uuid;
  v_e7 uuid;
  v_o15 uuid;
  v_o16 uuid;
  v_o19 uuid;
  v_o19b uuid;
  v_o20 uuid;
  v_o21 uuid;
  v_o22 uuid;
  v_o23 uuid;
  v_o26 uuid;
  v_o27 uuid;
  v_o28 uuid;
  v_o32 uuid := gen_random_uuid();
  v_o33 uuid;
  v_o34 uuid;
  v_o35 uuid;
  v_o35b uuid;
  v_o36 uuid;
  v_o37a uuid;
  v_o37b uuid;
  v_o38a uuid;
  v_o38b uuid;
  v_o40 uuid;
  v_o41 uuid;
  v_o42 uuid;
  v_r14 uuid := gen_random_uuid();
  v_r15a uuid;
  v_r15x uuid;
  v_r15b uuid;
  v_r16a uuid;
  v_r16b uuid;
  v_r20 uuid;
  v_r20n uuid;
  v_r21a uuid;
  v_r21b uuid;
  v_r22a uuid;
  v_r22b uuid;
  v_r22c uuid;
  v_r23 uuid;
  v_r26 uuid;
  v_r27 uuid;
  v_r28 uuid;
  v_r32 uuid := gen_random_uuid();
  v_r33 uuid;
  v_r35 uuid;
  v_r35b uuid;
  v_r35c uuid;
  v_r39 uuid;
  v_r40 uuid;
  v_o44 uuid;
  v_r44 uuid;
  v_ext uuid := gen_random_uuid();
  v_caso text := '24';
begin
  if current_setting('rls.txid', true) is distinct from txid_current()::text then
    raise exception 'rls-simulacion: correr el archivo entero de una vez (BEGIN … ROLLBACK), no una sección suelta';
  end if;
  if to_regclass('public.compras_ordenes') is null or to_regprocedure('public.compras_orden_cambiar(uuid,text,text,text)') is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 24    compras · falta 29-compras.sql', true);
    return;
  end if;
  if v_miembro is null or v_admin is null then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 24    compras · faltan las cuentas miembro o admin', true);
    return;
  end if;
  v_jm := json_build_object('sub', v_miembro, 'role', 'authenticated', 'aal', 'aal1')::text;
  v_ja := json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text;
  v_inv := to_regclass('public.inventario_documentos') is not null;
  -- Lo que da pg_temp.prueba_rls_com_cuadre cuando todo cuadra
  v_cero := case when v_inv then '0/0 0/0/0/0' else '0/0' end;
  v_puente := v_inv and to_regprocedure('public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)') is not null
              and exists (select 1 from pg_catalog.pg_constraint k
                           where k.conrelid = 'public.compras_recepciones'::regclass and k.conname = 'compras_recepciones_bodega_id_fkey');

  -- Datos de prueba, como postgres: módulos (Existencias inactivo en los
  -- casos base), sin fecha de bloqueo que estorbe, sin umbral y sin negativas
  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.com_error', '', true);
  begin
    insert into public.modulos_instalacion (slug, activo) values ('productos', true), ('terceros', true), ('compras', true)
    on conflict (slug) do update set activo = true;
    insert into public.modulos_instalacion (slug, activo) values ('inventario', false)
    on conflict (slug) do update set activo = false;
  exception when others then
    perform set_config('rls.res', current_setting('rls.res') || E'\nOMITIDO 24    compras · no se pudo activar el módulo en la transacción: ' || sqlstate, true);
    return;
  end;

  -- Red de la sección (sin sangría propia), como en la 23: un error que
  -- ningún caso captura deshace lo escrito por la sección y queda como FALLA
  -- del caso en curso (v_caso); los casos que siguen no corren, pero la
  -- simulación llega al resultado
  begin
  v_hoy := (now() at time zone public.zona_instalacion())::date;
  select i.moneda_base into v_moneda from public.instalacion i where i.id = 1;
  v_otra := case when v_moneda = 'USD' then 'EUR' else 'USD' end;
  insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre para la simulación');
  update public.instalacion
     set ajustes = case when v_inv then jsonb_set(ajustes #- '{compras,umbral_aprobacion}', '{inventario}',
                                                  coalesce(ajustes -> 'inventario', '{}'::jsonb) || '{"negativas": false}'::jsonb)
                        else ajustes #- '{compras,umbral_aprobacion}' end
   where id = 1;

  -- Membresías controladas (B6): solo la miembro y la admin de prueba tienen
  -- roles, y ningún rol que no sea de prueba da permisos de Compras ni de
  -- Existencias
  delete from public.user_roles ur where ur.user_id not in (v_miembro, v_admin);
  delete from public.user_roles ur where ur.user_id = v_miembro and ur.role like 'prueba-rls-%';
  update public.roles k
     set permissions = array(select x from unnest(k.permissions) x
                              where x not in ('app_compras', 'edit_compras', 'aprobar_compras', 'recibir_compras',
                                              'app_inventario', 'edit_inventario', 'publicar_inventario', 'ver_costos'))
   where k.name not like 'prueba-rls-%';
  insert into public.roles (name, permissions) values
    ('prueba-rls-com-ver', array['app_compras']),
    ('prueba-rls-com-edit', array['app_compras', 'edit_compras']),
    ('prueba-rls-com-apr', array['app_compras', 'edit_compras', 'aprobar_compras']),
    ('prueba-rls-com-rec', array['app_compras', 'recibir_compras']),
    ('prueba-rls-com-inv', array['app_inventario', 'publicar_inventario']),
    ('prueba-rls-com-pub', array['publicar_inventario']),
    ('prueba-rls-com-solo-apr', array['aprobar_compras']);

  -- Catálogo, terceros y bodega
  insert into public.productos_unidades (clave, nombre, decimales) values ('prueba_rls_com_media', 'Prueba RLS com media', 0)
  on conflict do nothing;
  insert into public.productos_impuestos (clave, nombre, tipo, tratamiento, porcentaje)
  values ('prueba_rls_com_arch', 'Prueba RLS archivado', 'otro', 'gravado', 8);
  -- Clase de IVA propia, al 19 %: los productos de la sección no toman la
  -- predeterminada, que depende de la base (la sección 18 deja la suya, al 7 %)
  insert into public.productos_impuestos (clave, nombre, tipo, tratamiento, porcentaje)
  values ('prueba_rls_com_iva', 'Prueba RLS com IVA', 'iva', 'gravado', 19);
  update public.productos_impuestos set archivado_en = now() where clave = 'prueba_rls_com_arch';
  insert into public.productos (id, codigo, nombre) values (v_p1, 'PRUEBA-RLS-COM-1', 'Prueba RLS com uno');
  insert into public.productos (id, codigo, nombre) values (v_pc, 'PRUEBA-RLS-COM-C', 'Prueba RLS com caja');
  insert into public.productos (id, codigo, nombre, unidad_base, impuesto) values (v_pk, 'PRUEBA-RLS-COM-K', 'Prueba RLS com kilo', 'kg', 'iva_excluido');
  insert into public.productos (id, codigo, nombre, tipo) values (v_pv, 'PRUEBA-RLS-COM-V', 'Prueba RLS com servicio', 'servicio');
  insert into public.productos (id, codigo, nombre, comprable) values (v_pn, 'PRUEBA-RLS-COM-N', 'Prueba RLS com no comprable', false);
  insert into public.productos (id, codigo, nombre) values (v_pa, 'PRUEBA-RLS-COM-A', 'Prueba RLS com archivado');
  insert into public.productos (id, codigo, nombre) values (v_ph, 'PRUEBA-RLS-COM-H', 'Prueba RLS com media unidad');
  insert into public.productos_conversiones (producto_id, unidad, factor) values
    (v_pc, 'caja', 12), (v_pc, 'paquete', 6), (v_ph, 'prueba_rls_com_media', 0.5);
  if v_inv then
    execute format('insert into public.productos (id, codigo, nombre, seguimiento) values (%L, %L, %L, %L), (%L, %L, %L, %L)',
                   v_pl, 'PRUEBA-RLS-COM-L', 'Prueba RLS com lote', 'lote', v_ps, 'PRUEBA-RLS-COM-S', 'Prueba RLS com serie', 'serie');
    execute 'insert into public.inventario_bodegas (codigo, nombre) values (''PRUEBA-RLS-COM-B'', ''Prueba RLS compras'') returning id' into v_b;
  end if;
  update public.productos set impuesto = 'prueba_rls_com_iva' where id in (v_p1, v_pc, v_pv, v_pn, v_pa, v_ph, v_pl, v_ps);
  -- Documentos de los terceros: libres en la base, como en la 23 (la
  -- función se crea de nuevo porque la 23 pudo omitirse o deshacerse)
  create or replace function pg_temp.prueba_rls_doc_libre(p_base bigint) returns text language plpgsql as $f$
  declare
    v bigint := p_base;
  begin
    while exists (select 1 from public.terceros t where t.numero_documento = v::text)
          or v::text = any (string_to_array(current_setting('rls.docs', true), ',')) loop
      v := v + 1;
    end loop;
    perform set_config('rls.docs', concat_ws(',', nullif(current_setting('rls.docs', true), ''), v::text), true);
    return v::text;
  end;
  $f$;
  insert into public.terceros (id, naturaleza, tipo_documento, numero_documento, nombres) values
    (v_t, 'natural', 'cc', pg_temp.prueba_rls_doc_libre(1029391), 'Prueba RLS proveedor'),
    (v_t2, 'natural', 'cc', pg_temp.prueba_rls_doc_libre(1029392), 'Prueba RLS sin rol'),
    (v_ta, 'natural', 'cc', pg_temp.prueba_rls_doc_libre(1029393), 'Prueba RLS archivado');

  -- Funciones temporales de la prueba (pg_temp, se deshacen con todo)
  create function pg_temp.prueba_rls_com_rol(p_usuario uuid, p_roles text[]) returns void language plpgsql as $f$
  begin
    perform set_config('request.jwt.claims', '', true);
    delete from public.user_roles where user_id = p_usuario and role like 'prueba-rls-com-%';
    insert into public.user_roles (user_id, role) select p_usuario, x from unnest(coalesce(p_roles, '{}')) x;
  end;
  $f$;

  -- Umbral de aprobación: null (SQL) quita la clave; un jsonb la fija
  create function pg_temp.prueba_rls_com_umbral(p jsonb) returns void language sql as $f$
    update public.instalacion
       set ajustes = case when p is null then ajustes #- '{compras,umbral_aprobacion}'
                          else jsonb_set(ajustes, '{compras}', coalesce(ajustes -> 'compras', '{}'::jsonb) || jsonb_build_object('umbral_aprobacion', p)) end
     where id = 1;
  $f$;

  -- Ejecuta p_sql con la sesión de p_claims (como authenticated) o, con
  -- null, como postgres: una consulta devuelve su primer valor; un insert,
  -- «entró»; un update o un delete, «N filas»; un error, el SQLSTATE con su
  -- pista o el nombre de la restricción
  create function pg_temp.prueba_rls_com_como(p_claims text, p_sql text) returns text language plpgsql as $f$
  declare
    v text;
    w text;
    c text;
    n bigint;
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims, ''), true);
    if p_claims is not null then
      set local role authenticated;
    end if;
    begin
      if p_sql ~* '^[[:space:]]*(select|with)' then
        execute p_sql into v;
        v := coalesce(v, 'nulo');
      else
        execute p_sql;
        get diagnostics n = row_count;
        v := case when p_sql ~* '^[[:space:]]*insert' then 'entró' else n || ' filas' end;
      end if;
    exception when others then
      -- Solo la pista propia (un identificador): otra de la base, como la de
      -- Supabase en un 42501 por falta de grant, se descarta
      get stacked diagnostics w = pg_exception_hint, c = constraint_name;
      v := rtrim(sqlstate || ' ' || coalesce(substring(w from '^[a-z][a-z0-9_]*$'), c, ''));
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return v;
  end;
  $f$;

  -- Orden con sus líneas, con la sesión de p_claims o como postgres. Cada
  -- línea: p (producto), c (cantidad), u (unidad), precio e imp (clase).
  -- Devuelve el id; ante un error, null y el error en rls.com_error
  create function pg_temp.prueba_rls_com_orden(p_claims text, p_tercero uuid, p_lineas jsonb, p_fecha date default null)
  returns uuid language plpgsql as $f$
  declare
    v_id uuid := gen_random_uuid();
    x record;
    w text;
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims, ''), true);
    if p_claims is not null then
      set local role authenticated;
    end if;
    insert into public.compras_ordenes (id, tercero_id, fecha) values (v_id, p_tercero, p_fecha);
    for x in select e.value as f, e.n from jsonb_array_elements(coalesce(p_lineas, '[]'::jsonb)) with ordinality as e(value, n) loop
      insert into public.compras_ordenes_lineas (id, orden_id, orden, producto_id, unidad, cantidad, precio_unitario, impuesto)
      values (gen_random_uuid(), v_id, x.n, (x.f ->> 'p')::uuid, x.f ->> 'u', (x.f ->> 'c')::numeric, (x.f ->> 'precio')::numeric, x.f ->> 'imp');
    end loop;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return v_id;
  exception when others then
    get stacked diagnostics w = pg_exception_hint;
    perform set_config('rls.com_error', rtrim(sqlstate || ' ' || coalesce(substring(w from '^[a-z][a-z0-9_]*$'), '')), true);
    return null;
  end;
  $f$;

  -- Recepción con sus líneas, como postgres. Cada línea: n (número de la
  -- línea de la orden), c, u, lote y vence. Ante un error, null
  create function pg_temp.prueba_rls_com_recepcion(p_orden uuid, p_lineas jsonb, p_bodega uuid default null, p_fecha date default null)
  returns uuid language plpgsql as $f$
  declare
    v_id uuid := gen_random_uuid();
    x record;
    w text;
  begin
    perform set_config('request.jwt.claims', '', true);
    insert into public.compras_recepciones (id, orden_id, fecha, bodega_id) values (v_id, p_orden, p_fecha, p_bodega);
    for x in select e.value as f, e.n from jsonb_array_elements(coalesce(p_lineas, '[]'::jsonb)) with ordinality as e(value, n) loop
      insert into public.compras_recepciones_lineas (recepcion_id, orden_linea_id, orden, unidad, cantidad, lote_codigo, lote_vencimiento)
      values (v_id, (select l.id from public.compras_ordenes_lineas l where l.orden_id = p_orden and l.orden = (x.f ->> 'n')::int),
              x.n, x.f ->> 'u', (x.f ->> 'c')::numeric, x.f ->> 'lote', (x.f ->> 'vence')::date);
    end loop;
    return v_id;
  exception when others then
    get stacked diagnostics w = pg_exception_hint;
    perform set_config('rls.com_error', rtrim(sqlstate || ' ' || coalesce(substring(w from '^[a-z][a-z0-9_]*$'), '')), true);
    return null;
  end;
  $f$;

  -- Acción sobre la orden por RPC con la sesión de p_claims y la huella que
  -- esa sesión lee antes ('nula' manda p_version nula; otro texto se manda
  -- tal cual). Devuelve el estado de la orden después, o el SQLSTATE con la
  -- pista
  create function pg_temp.prueba_rls_com_accion(p_claims text, p_id uuid, p_accion text, p_motivo text default null,
                                                 p_version text default null)
  returns text language plpgsql as $f$
  declare
    v text;
    w text;
    v_h text;
  begin
    perform set_config('request.jwt.claims', p_claims, true);
    set local role authenticated;
    begin
      v_h := case when p_version = 'nula' then null when p_version is null then public.compras_orden_huella(p_id) else p_version end;
      perform public.compras_orden_cambiar(p_id, p_accion, v_h, p_motivo);
      v := 'hecho';
    exception when others then
      get stacked diagnostics w = pg_exception_hint;
      v := rtrim(sqlstate || ' ' || coalesce(substring(w from '^[a-z][a-z0-9_]*$'), ''));
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    if v = 'hecho' then
      select o.estado into v from public.compras_ordenes o where o.id = p_id;
    end if;
    return v;
  end;
  $f$;

  -- Publicar o anular una recepción por RPC: el estado de la recepción
  -- después, o el SQLSTATE con la pista
  create function pg_temp.prueba_rls_com_rec(p_claims text, p_id uuid, p_accion text, p_motivo text default null)
  returns text language plpgsql as $f$
  declare
    v text;
    w text;
  begin
    perform set_config('request.jwt.claims', p_claims, true);
    set local role authenticated;
    begin
      perform public.compras_recepcion_cambiar(p_id, p_accion, p_motivo);
      v := 'hecho';
    exception when others then
      get stacked diagnostics w = pg_exception_hint;
      v := rtrim(sqlstate || ' ' || coalesce(substring(w from '^[a-z][a-z0-9_]*$'), ''));
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    if v = 'hecho' then
      select k.estado into v from public.compras_recepciones k where k.id = p_id;
    end if;
    return v;
  end;
  $f$;

  -- Comprobaciones 54 y 55 y, con Existencias, la 36, la 37 y los datos de
  -- la 58: '0/0' o '0/0 0/0/0/0'
  create function pg_temp.prueba_rls_com_cuadre() returns text language plpgsql as $f$
  declare
    v text;
    n54 int;
    n55 int;
    n36 int;
    n37 int;
    n58a int;
    n58b int;
  begin
    select count(*) into n54
      from public.compras_ordenes_lineas l
      full outer join (select rl.orden_linea_id, sum(rl.cantidad_base) as q
                         from public.compras_recepciones_lineas rl
                         join public.compras_recepciones k on k.id = rl.recepcion_id and k.estado = 'publicada'
                        group by rl.orden_linea_id) x on x.orden_linea_id = l.id
     where coalesce(l.cantidad_recibida_base, 0) <> coalesce(x.q, 0);
    select (select count(*) from public.compras_ordenes_lineas l where l.cantidad_recibida_base > l.cantidad_base)
         + (select count(*) from public.compras_ordenes o
             where o.estado in ('borrador', 'por_aprobar', 'aprobada', 'anulada')
               and exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base > 0))
         + (select count(*) from public.compras_ordenes o
             where o.estado = 'recibida'
               and exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base < l.cantidad_base))
         + (select count(*) from public.compras_ordenes o
             where o.estado = 'recibida_parcial'
               and (not exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base > 0)
                    or not exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base < l.cantidad_base)))
         + (select count(*) from public.compras_recepciones k join public.compras_ordenes o on o.id = k.orden_id
             where k.estado = 'publicada' and o.estado in ('borrador', 'por_aprobar'))
      into n55;
    v := n54 || '/' || n55;
    if to_regclass('public.inventario_movimientos') is not null then
      select count(*) into n36
        from public.inventario_saldos s
        full outer join (select x.producto_id, x.bodega_id, x.lote_id, sum(x.q) as q
                           from (select m.producto_id, m.hacia_id as bodega_id, m.lote_id, m.cantidad as q from public.inventario_movimientos m
                                 union all
                                 select m.producto_id, m.desde_id, m.lote_id, -m.cantidad from public.inventario_movimientos m) x
                           join public.inventario_bodegas b on b.id = x.bodega_id and b.tipo = 'interna'
                          group by x.producto_id, x.bodega_id, x.lote_id) l
          on l.producto_id = s.producto_id and l.bodega_id = s.bodega_id
         and coalesce(l.lote_id, '00000000-0000-0000-0000-000000000000'::uuid) = coalesce(s.lote_id, '00000000-0000-0000-0000-000000000000'::uuid)
       where coalesce(s.cantidad, 0) <> coalesce(l.q, 0);
      select count(*) into n37
        from public.inventario_costos c
        full outer join (select s.producto_id, sum(s.cantidad) as q from public.inventario_saldos s group by s.producto_id) s
          on s.producto_id = c.producto_id
       where coalesce(c.cantidad, 0) <> coalesce(s.q, 0) or (coalesce(c.cantidad, 0) = 0 and coalesce(c.valor, 0) <> 0);
      select count(*) into n58a
        from public.compras_recepciones k
        left join public.inventario_documentos d on d.id = k.entrada_id
       where k.mueve_existencias
         and (d.id is null or d.origen <> 'compras' or d.origen_id is distinct from k.id
              or (k.estado = 'publicada') <> (d.estado = 'publicado') or (k.estado = 'anulada') <> (d.estado = 'anulado'));
      select count(*) into n58b
        from (select k.id, rl.producto_id, sum(rl.cantidad_base) as q
                from public.compras_recepciones k
                join public.compras_recepciones_lineas rl on rl.recepcion_id = k.id
                join public.productos p on p.id = rl.producto_id and p.tipo = 'bien'
               where k.mueve_existencias group by k.id, rl.producto_id) a
        full outer join (select k.id, l.producto_id, sum(l.cantidad_base) as q
                           from public.compras_recepciones k
                           join public.inventario_lineas l on l.documento_id = k.entrada_id
                          where k.mueve_existencias group by k.id, l.producto_id) b
          on b.id = a.id and b.producto_id = a.producto_id
       where coalesce(a.q, 0) <> coalesce(b.q, 0);
      v := v || ' ' || n36 || '/' || n37 || '/' || n58a || '/' || n58b;
    end if;
    return v;
  end;
  $f$;

  -- 24.3 Con edit_compras: alta mandando estado, número, total o autoría
  -- (sin grant de columna); alta válida con id del formulario; repetirla
  v_caso := '24.3';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
  v := pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_ordenes (tercero_id, estado) values (%L, ''aprobada'')', v_t))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_ordenes (tercero_id, numero) values (%L, ''OC-PRUEBA'')', v_t))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_ordenes (tercero_id, total) values (%L, 1)', v_t))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_ordenes (tercero_id, created_by) values (%L, %L)', v_t, v_admin))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_ordenes (id, tercero_id, creado_via) values (%L, %L, ''api'')', v_o3, v_t))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_ordenes (id, tercero_id, creado_via) values (%L, %L, ''api'')', v_o3, v_t));
  v := v || coalesce((select ' ' || o.estado || case when o.created_by = v_miembro and o.numero is null and o.editores = '{}' then ' miembro' else ' otro' end
                        from public.compras_ordenes o where o.id = v_o3), ' sin fila');
  r := r || E'\n' || case when v = '42501 / 42501 / 42501 / 42501 / entró / 23505 compras_ordenes_pkey borrador miembro' then 'OK      ' else 'FALLA   ' end || '24.3  con edit_compras: alta con estado, número, total o autoría (sin grant); válida; repetida → 42501 ×4 / entró / 23505 compras_ordenes_pkey, borrador del miembro · ' || v;

  -- 24.4 Líneas que la base rechaza, columnas sin grant, línea válida sin
  -- clase, con la excluida y con una clase archivada
  v_caso := '24.4';
  v := '';
  foreach v_x in array array[
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, precio_unitario) values (%L, %L, 1, 10)', v_o3, v_pn),
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, precio_unitario) values (%L, %L, 0, 10)', v_o3, v_p1),
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, precio_unitario) values (%L, %L, 1.5, 10)', v_o3, v_p1),
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, precio_unitario) values (%L, %L, 1, -1)', v_o3, v_p1),
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, subtotal) values (%L, %L, 1, 10)', v_o3, v_p1),
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, porcentaje_impuesto) values (%L, %L, 1, 0)', v_o3, v_p1),
    format('insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, cantidad_recibida_base) values (%L, %L, 1, 1)', v_o3, v_p1)] loop
    v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, v_x);
  end loop;
  v_l := gen_random_uuid();
  v_l2 := gen_random_uuid();
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_ordenes_lineas (id, orden_id, producto_id, cantidad, precio_unitario) values (%L, %L, %L, 3, 1000.555)',
         v_l, v_o3, v_p1));
  v := v || coalesce((select ' ' || trim_scale(l.subtotal) || ' ' || l.subtotal_moneda || ' ' || l.impuesto
                        from public.compras_ordenes_lineas l where l.id = v_l), ' sin fila');
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_ordenes_lineas (id, orden_id, producto_id, cantidad, precio_unitario, impuesto) values (%L, %L, %L, 1, 10, ''iva_excluido'')',
         v_l2, v_o3, v_p1));
  v := v || coalesce((select ' ' || l.impuesto || ' ' || trim_scale(l.porcentaje_impuesto) from public.compras_ordenes_lineas l where l.id = v_l2), ' sin fila');
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_ordenes_lineas (orden_id, producto_id, cantidad, precio_unitario, impuesto) values (%L, %L, 1, 10, ''prueba_rls_com_arch'')',
         v_o3, v_p1));
  v := substr(v, 4);
  r := r || E'\n' || case when v = '23514 compras_no_comprable / 23514 compras_cantidad / 23514 compras_decimales / 23514 compras_ordenes_lineas_precio_unitario_check / 42501 / 42501 / 42501 / entró 3001.67 ' || v_moneda || ' prueba_rls_com_iva / entró iva_excluido 0 / 23514 productos_impuesto_archivado' then 'OK      ' else 'FALLA   ' end || '24.4  líneas: no comprable, cantidad 0, 1,5 und, precio −1; subtotal, porcentaje o recibido (sin grant); válida; excluida; clase archivada → 23514 ×4 / 42501 ×3 / entró 3001.67 en la moneda base con la clase del producto / entró excluida 0 / 23514 productos_impuesto_archivado · ' || v;

  -- 24.5 Las tres líneas de 5.2 del diseño y su desglose
  v_caso := '24.5';
  v_o5 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(
            jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67),
            jsonb_build_object('p', v_pc, 'c', 3, 'u', 'caja', 'precio', 99999.99),
            jsonb_build_object('p', v_pk, 'c', 2.5, 'precio', 4000, 'imp', 'iva_excluido')));
  v := pg_temp.prueba_rls_com_como(v_jm, format(
         'select string_agg(d.impuesto || '':'' || d.base::numeric(20, 2) || '':'' || d.valor::numeric(20, 2), '','' order by d.impuesto) from public.compras_orden_desglose(%L) d',
         v_o5));
  r := r || E'\n' || case when v = 'iva_excluido:10000.00:0.00,prueba_rls_com_iva:423456.67:80456.77' then 'OK      ' else 'FALLA   ' end || '24.5  desglose de las tres líneas de 5.2 → excluido 10 000 / 0; IVA 423 456,67 / 80 456,77 · ' || v || ' ' || current_setting('rls.com_error');

  -- 24.6 Sin umbral: emitir
  v_caso := '24.6';
  select count(*) into v_n from public.audit_log a where a.action = 'estados.transicion' and a.entity_id = v_o5::text and a.user_id = v_miembro;
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o5, 'emitir');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') || case when o.numero is not null then ' con número' else ' sin número' end
                             || ' ' || trim_scale(o.total) || ' ' || (select count(*) from public.compras_ordenes_impuestos k where k.orden_id = o.id)
                        from public.compras_ordenes o where o.id = v_o5), ' sin fila');
  v := v || ' ' || coalesce((select x.creado_via from public.terceros_roles x where x.tercero_id = v_t and x.rol = 'proveedor'), 'sin rol')
       || ' ' || (select count(*) from public.terceros_cambios c where c.tercero_id = v_t and c.entidad = 'rol' and c.operacion = 'insert')
       || ' ' || ((select count(*) from public.audit_log a
                    where a.action = 'estados.transicion' and a.entity_id = v_o5::text and a.user_id = v_miembro) - v_n);
  r := r || E'\n' || case when v = 'aprobada automatica con número 513913.44 2 regla 1 1' then 'OK      ' else 'FALLA   ' end || '24.6  sin umbral: emitir → aprobada automática con número, total 513 913,44, dos clases, rol proveedor por regla con su historial y una transición del miembro · ' || v;

  -- 24.7 Umbral 100 000: emitir; la transición directa; las funciones del dueño
  v_caso := '24.7';
  perform pg_temp.prueba_rls_com_umbral('100000'::jsonb);
  v_o7 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o7, 'emitir');
  v := v || coalesce((select ' ' || trim_scale(o.umbral_aprobacion) from public.compras_ordenes o where o.id = v_o7), ' sin umbral');
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-apr']);
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'select ''transición'' from public.aplicar_transicion(''compras_orden'', %L, ''por_aprobar'', ''aprobada'')', v_o7));
  v := v || ' / ' || has_function_privilege('authenticated', 'public.series_siguiente(text,date)', 'execute')::text
       || ' ' || has_function_privilege('authenticated', 'public.compras_aprobadores(uuid[])', 'execute')::text
       || ' ' || has_function_privilege('authenticated', 'public.terceros_rol_asegurar(uuid,text)', 'execute')::text;
  r := r || E'\n' || case when v = 'por_aprobar 100000 / 42501 / false false false' then 'OK      ' else 'FALLA   ' end || '24.7  umbral 100 000: emitir; aplicar_transicion directa con aprobar_compras; authenticated ejecuta series_siguiente, compras_aprobadores, terceros_rol_asegurar → por_aprobar 100000 / 42501 / false ×3 · ' || v;

  -- 24.8 Dos aprobadores (la miembro con aprobar_compras y la admin): la
  -- miembro, que la creó, aprueba; la admin aprueba
  v_caso := '24.8';
  v_o8 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o8, 'emitir');
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o8, 'aprobar') || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o8, 'aprobar');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') || case when o.aprobada_por = v_admin then ' admin' else ' otro' end
                        from public.compras_ordenes o where o.id = v_o8), '');
  r := r || E'\n' || case when w = 'por_aprobar' and v = '42501 compras_autoaprobacion / aprobada aprobador admin' then 'OK      ' else 'FALLA   ' end || '24.8  dos aprobadores: aprueba la autora; aprueba la admin → 42501 compras_autoaprobacion / aprobada por aprobador, la admin · ' || w || ' / ' || v;

  -- 24.9 Un solo aprobador (la miembro sin aprobar_compras): la admin crea,
  -- emite y aprueba
  v_caso := '24.9';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
  v_o9 := pg_temp.prueba_rls_com_orden(v_ja, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  w := pg_temp.prueba_rls_com_accion(v_ja, v_o9, 'emitir');
  v := public.compras_aprobadores('{}')::text || ' '
       || public.compras_aprobadores((select coalesce(o.autores, '{}') from public.compras_ordenes o where o.id = v_o9))::text;
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o9, 'aprobar');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') || case when o.aprobada_por = v_admin then ' admin' else ' otro' end
                        from public.compras_ordenes o where o.id = v_o9), '');
  r := r || E'\n' || case when w = 'por_aprobar' and v = '1 0 / aprobada autoaprobada admin' then 'OK      ' else 'FALLA   ' end || '24.9  un solo aprobador: compras_aprobadores sin excluir y sin los autores; la admin aprueba lo suyo → 1 0 / aprobada autoaprobada por la admin · ' || w || ' / ' || v;

  -- 24.10 Devolver sin motivo; con motivo; volver a emitir
  v_caso := '24.10';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-apr']);
  v_o10 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o10, 'emitir');
  select o.numero into v_num from public.compras_ordenes o where o.id = v_o10;
  v := pg_temp.prueba_rls_com_accion(v_ja, v_o10, 'devolver') || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o10, 'devolver', 'Prueba RLS devuelve');
  v := v || coalesce((select ' ' || case when o.total is null and o.subtotal is null and o.impuestos is null and o.autores is null then 'nulos' else 'con totales' end
                             || ' ' || (select count(*) from public.compras_ordenes_impuestos k where k.orden_id = o.id)
                             || case when o.numero = v_num then ' conservado' else ' otro número' end
                        from public.compras_ordenes o where o.id = v_o10), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o10, 'emitir');
  v := v || coalesce((select case when o.numero = v_num then ' mismo' else ' otro' end from public.compras_ordenes o where o.id = v_o10), '');
  r := r || E'\n' || case when w = 'por_aprobar' and v = '22023 compras_motivo / borrador nulos 0 conservado / por_aprobar mismo' then 'OK      ' else 'FALLA   ' end || '24.10 devolver sin motivo; con motivo; volver a emitir → 22023 / borrador sin totales ni desglose con el número / por_aprobar con el mismo número · ' || v;

  -- 24.11 Umbral de texto con total 1 (falla cerrado); umbral null en JSON
  v_caso := '24.11';
  perform pg_temp.prueba_rls_com_umbral('"abc"'::jsonb);
  v_o11a := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pk, 'c', 1, 'precio', 1, 'imp', 'iva_excluido')));
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o11a, 'emitir');
  perform pg_temp.prueba_rls_com_umbral('null'::jsonb);
  v_o11b := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pk, 'c', 1, 'precio', 10000000, 'imp', 'iva_excluido')));
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o11b, 'emitir');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') from public.compras_ordenes o where o.id = v_o11b), '');
  perform pg_temp.prueba_rls_com_umbral(null);
  r := r || E'\n' || case when v = 'por_aprobar / aprobada automatica' then 'OK      ' else 'FALLA   ' end || '24.11 umbral "abc" con total 1; umbral null con total 10 000 000 → por_aprobar (falla cerrado) / aprobada automática · ' || v;

  -- 24.12 Emitir lo que no se emite: sin líneas, sin precio, producto
  -- archivado, tercero archivado, fecha de mañana, fecha cerrada y otra
  -- moneda base; ninguna sale de borrador ni toma número
  v_caso := '24.12';
  v_e1 := pg_temp.prueba_rls_com_orden(v_jm, v_t, '[]'::jsonb);
  v_e2 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1)));
  v_e3 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pa, 'c', 1, 'precio', 10)));
  v_e4 := pg_temp.prueba_rls_com_orden(v_jm, v_ta, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
  v_e5 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)), v_hoy + 1);
  v_e6 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)), v_hoy - 20);
  v_e7 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
  update public.productos set archivado_en = now() where id = v_pa;
  update public.terceros set archivado_en = now() where id = v_ta;
  v := pg_temp.prueba_rls_com_accion(v_jm, v_e1, 'emitir')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e2, 'emitir')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e3, 'emitir')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e4, 'emitir')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e5, 'emitir');
  insert into public.bloqueos (fecha, motivo) values (v_hoy - 10, 'Prueba RLS cierra para 24.12');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e6, 'emitir');
  insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre para la simulación');
  update public.instalacion set moneda_base = v_otra where id = 1;
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e7, 'emitir');
  update public.instalacion set moneda_base = v_moneda where id = 1;
  select count(*) into v_n from public.compras_ordenes o
   where o.id in (v_e1, v_e2, v_e3, v_e4, v_e5, v_e6, v_e7) and o.estado = 'borrador' and o.numero is null;
  r := r || E'\n' || case when v = '23514 compras_sin_lineas / 23514 compras_sin_precio / 23514 compras_producto_archivado / 23514 compras_tercero_archivado / 22023 compras_fecha_futura / 23514 bloqueo_periodo / 23514 compras_moneda' and v_n = 7 then 'OK      ' else 'FALLA   ' end || '24.12 emitir sin líneas, sin precio, producto o tercero archivado, fecha de mañana, fecha cerrada y otra moneda base → su pista ×7 y siete borradores sin número · ' || v || ' / ' || v_n;

  -- 24.13 Orden aprobada (24.6): cabecera, línea, borrado y copia del
  -- tercero, como la miembro con edit_compras y como postgres
  v_caso := '24.13';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
  v := pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes set referencia = ''Prueba'' where id = %L', v_o5))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes_lineas set cantidad = 1 where orden_id = %L', v_o5))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('delete from public.compras_ordenes where id = %L', v_o5))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes set tercero_nombre = null where id = %L', v_o5))
       || ' / ' || pg_temp.prueba_rls_com_como(null, format('update public.compras_ordenes set tercero_nombre = null where id = %L', v_o5));
  r := r || E'\n' || case when v = '0 filas / 0 filas / 0 filas / 0 filas / 42501 terceros_referencia_cerrada' then 'OK      ' else 'FALLA   ' end || '24.13 orden aprobada: cabecera, línea, borrado y copia del tercero; postgres la copia → 0 filas ×4 / 42501 terceros_referencia_cerrada · ' || v;

  -- 24.14 Recepciones: sin recibir_compras; contra un borrador y una por
  -- aprobar; válida; línea de otra orden; mandando producto_id; sin él
  v_caso := '24.14';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-ver']);
  v := pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_recepciones (orden_id) values (%L)', v_o5));
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec']);
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_recepciones (orden_id) values (%L)', v_o3))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_recepciones (orden_id) values (%L)', v_o7))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_recepciones (id, orden_id) values (%L, %L)', v_r14, v_o5));
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_recepciones_lineas (recepcion_id, orden_linea_id, cantidad) values (%L, (select l.id from public.compras_ordenes_lineas l where l.orden_id = %L and l.orden = 1), 1)',
         v_r14, v_o8))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_recepciones_lineas (recepcion_id, orden_linea_id, producto_id, cantidad) values (%L, (select l.id from public.compras_ordenes_lineas l where l.orden_id = %L and l.orden = 1), %L, 1)',
         v_r14, v_o5, v_pk))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_recepciones_lineas (recepcion_id, orden_linea_id, cantidad) values (%L, (select l.id from public.compras_ordenes_lineas l where l.orden_id = %L and l.orden = 1), 1)',
         v_r14, v_o5));
  v := v || case when exists (select 1 from public.compras_recepciones_lineas l where l.recepcion_id = v_r14 and l.producto_id = v_p1) then ' del pedido' else ' otro producto' end;
  r := r || E'\n' || case when v = '42501 / 23514 compras_orden_no_recibe / 23514 compras_orden_no_recibe / entró / 23514 compras_linea_ajena / 42501 / entró del pedido' then 'OK      ' else 'FALLA   ' end || '24.14 recepción sin recibir_compras; contra borrador y por aprobar; válida; línea ajena; producto mandado; sin él → 42501 / 23514 compras_orden_no_recibe ×2 / entró / 23514 compras_linea_ajena / 42501 / entró con el producto de la línea de la orden · ' || v;

  -- 24.15 Sin Existencias: recibir 4 de 10; 7 más (pasa de lo pedido); 6
  v_caso := '24.15';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit', 'prueba-rls-com-rec']);
  v_o15 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 100)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o15, 'emitir');
  v_r15a := pg_temp.prueba_rls_com_recepcion(v_o15, jsonb_build_array(jsonb_build_object('n', 1, 'c', 4)));
  v_r15x := pg_temp.prueba_rls_com_recepcion(v_o15, jsonb_build_array(jsonb_build_object('n', 1, 'c', 7)));
  v_r15b := pg_temp.prueba_rls_com_recepcion(v_o15, jsonb_build_array(jsonb_build_object('n', 1, 'c', 6)));
  v := pg_temp.prueba_rls_com_rec(v_jm, v_r15a, 'publicar');
  v := v || coalesce((select case when k.numero is not null then ' con número' else ' sin número' end || ' ' || coalesce(k.mueve_existencias::text, 'nulo')
                        from public.compras_recepciones k where k.id = v_r15a), '')
       || coalesce((select ' ' || trim_scale(l.cantidad_recibida_base) || ' ' || o.estado
                      from public.compras_ordenes_lineas l join public.compras_ordenes o on o.id = l.orden_id where l.orden_id = v_o15), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r15x, 'publicar') || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r15b, 'publicar');
  v := v || coalesce((select ' ' || o.estado from public.compras_ordenes o where o.id = v_o15), '');
  v_cuadre := pg_temp.prueba_rls_com_cuadre();
  r := r || E'\n' || case when w = 'aprobada' and v = 'publicada con número false 4 recibida_parcial / 23514 compras_sobre_recepcion / publicada recibida' and v_cuadre = v_cero then 'OK      ' else 'FALLA   ' end || '24.15 sin Existencias: recibir 4 de 10; 7 más; 6 → publicada con número, sin mover existencias, recibido 4, recibida en parte / 23514 compras_sobre_recepcion / publicada, recibida · ' || v || ' · cuadre ' || v_cuadre;

  -- 24.16 Orden de 3 cajas (factor 12): recibir 30 und; después 7 und
  v_caso := '24.16';
  v_o16 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pc, 'c', 3, 'u', 'caja', 'precio', 1200)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o16, 'emitir');
  v_r16a := pg_temp.prueba_rls_com_recepcion(v_o16, jsonb_build_array(jsonb_build_object('n', 1, 'c', 30, 'u', 'und')));
  v_r16b := pg_temp.prueba_rls_com_recepcion(v_o16, jsonb_build_array(jsonb_build_object('n', 1, 'c', 7, 'u', 'und')));
  v := pg_temp.prueba_rls_com_rec(v_jm, v_r16a, 'publicar');
  v := v || coalesce((select ' ' || o.estado || ' ' || trim_scale(l.cantidad_recibida_base)
                        from public.compras_ordenes_lineas l join public.compras_ordenes o on o.id = l.orden_id where l.orden_id = v_o16), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r16b, 'publicar');
  v_cuadre := pg_temp.prueba_rls_com_cuadre();
  r := r || E'\n' || case when v = 'publicada recibida_parcial 30 / 23514 compras_sobre_recepcion' and v_cuadre = v_cero then 'OK      ' else 'FALLA   ' end || '24.16 3 cajas de 12: recibir 30 und; 7 und más → recibida en parte con 30 / 23514 compras_sobre_recepcion (37 > 36) · ' || v || ' · cuadre ' || v_cuadre;

  -- 24.17 Anular la recepción de 6 de 24.15 sin motivo; con motivo; otra vez
  v_caso := '24.17';
  v := pg_temp.prueba_rls_com_rec(v_jm, v_r15b, 'anular')
       || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r15b, 'anular', 'Prueba RLS anula');
  v := v || coalesce((select ' ' || trim_scale(l.cantidad_recibida_base) || ' ' || o.estado
                        from public.compras_ordenes_lineas l join public.compras_ordenes o on o.id = l.orden_id where l.orden_id = v_o15), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r15b, 'anular', 'Prueba RLS anula');
  v_cuadre := pg_temp.prueba_rls_com_cuadre();
  r := r || E'\n' || case when v = '22023 compras_motivo / anulada 4 recibida_parcial / 40001 estados_conflicto' and v_cuadre = v_cero then 'OK      ' else 'FALLA   ' end || '24.17 anular recepción sin motivo; con motivo; otra vez → 22023 / anulada, recibido 4, recibida en parte / 40001 · ' || v || ' · cuadre ' || v_cuadre;

  -- 24.18 Cerrar la orden de 24.15 (recibida en parte) sin motivo; con
  -- motivo; publicar su recepción en borrador; anular la publicada
  v_caso := '24.18';
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o15, 'cerrar')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o15, 'cerrar', 'Prueba RLS cierra')
       || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r15x, 'publicar')
       || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r15a, 'anular', 'Prueba RLS anula');
  v_cuadre := pg_temp.prueba_rls_com_cuadre();
  r := r || E'\n' || case when v = '22023 compras_motivo / cerrada / 23514 compras_orden_no_recibe / 23514 compras_orden_cerrada' and v_cuadre = v_cero then 'OK      ' else 'FALLA   ' end || '24.18 cerrar en parte sin motivo; con motivo; publicar contra la cerrada; anular su recepción → 22023 / cerrada / 23514 compras_orden_no_recibe / 23514 compras_orden_cerrada · ' || v || ' · cuadre ' || v_cuadre;

  -- 24.19 Anular una orden aprobada con una recepción publicada (la de
  -- 24.16, devuelta a aprobada como postgres por la marca de 09c: no se
  -- llega por la API); una aprobada sin recepciones; una con fecha cerrada
  v_caso := '24.19';
  perform set_config('estados.transicion', 'compras_orden:' || v_o16 || ':aprobada', true);
  update public.compras_ordenes set estado = 'aprobada' where id = v_o16;
  perform set_config('estados.transicion', '', true);
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o16, 'anular', 'Prueba RLS anula la orden');
  perform set_config('estados.transicion', 'compras_orden:' || v_o16 || ':recibida_parcial', true);
  update public.compras_ordenes set estado = 'recibida_parcial' where id = v_o16;
  perform set_config('estados.transicion', '', true);
  v_o19 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o19, 'emitir');
  v_o19b := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)), v_hoy - 20);
  w := w || ' ' || pg_temp.prueba_rls_com_accion(v_jm, v_o19b, 'emitir');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o19, 'anular', 'Prueba RLS anula la orden');
  insert into public.bloqueos (fecha, motivo) values (v_hoy - 10, 'Prueba RLS cierra para 24.19');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o19b, 'anular', 'Prueba RLS anula la orden');
  insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre para la simulación');
  r := r || E'\n' || case when w = 'aprobada aprobada' and v = '23514 compras_orden_con_recepciones / anulada / anulada' then 'OK      ' else 'FALLA   ' end || '24.19 anular aprobada con recepción publicada; sin recepciones; con fecha en un periodo cerrado → 23514 compras_orden_con_recepciones / anulada / anulada (sin fecha de bloqueo) · ' || w || ' / ' || v;

  -- 24.28 Borrar un borrador de orden con líneas y uno de recepción con líneas
  v_caso := '24.28';
  v_o28 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10),
                                                                        jsonb_build_object('p', v_p1, 'c', 2, 'precio', 10)));
  v_r28 := pg_temp.prueba_rls_com_recepcion(v_o16, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1, 'u', 'und')));
  v := pg_temp.prueba_rls_com_como(v_jm, format('delete from public.compras_ordenes where id = %L', v_o28));
  v := v || ' ' || (select count(*) from public.compras_ordenes_lineas l where l.orden_id = v_o28);
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('delete from public.compras_recepciones where id = %L', v_r28));
  v := v || ' ' || (select count(*) from public.compras_recepciones_lineas l where l.recepcion_id = v_r28);
  r := r || E'\n' || case when v = '1 filas 0 / 1 filas 0' then 'OK      ' else 'FALLA   ' end || '24.28 borrar borrador de orden y de recepción con líneas → 1 fila sin líneas huérfanas ×2 · ' || v;

  -- 24.34 Rol a demanda: borrador con un tercero sin rol; borrarlo; emitir otra
  v_caso := '24.34';
  v_o34 := pg_temp.prueba_rls_com_orden(v_jm, v_t2, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
  v := (select count(*) from public.terceros_roles x where x.tercero_id = v_t2 and x.rol = 'proveedor')::text;
  w := pg_temp.prueba_rls_com_como(v_jm, format('delete from public.compras_ordenes where id = %L', v_o34));
  v := v || ' / ' || (select count(*) from public.terceros_roles x where x.tercero_id = v_t2 and x.rol = 'proveedor');
  v_o34 := pg_temp.prueba_rls_com_orden(v_jm, v_t2, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
  w := w || ' ' || pg_temp.prueba_rls_com_accion(v_jm, v_o34, 'emitir');
  v := v || ' / ' || (select count(*) from public.terceros_roles x where x.tercero_id = v_t2 and x.rol = 'proveedor');
  r := r || E'\n' || case when v = '0 / 0 / 1' then 'OK      ' else 'FALLA   ' end || '24.34 rol a demanda: borrador, borrado y emisión → sin rol / sin rol / rol proveedor · ' || v || ' (' || w || ')';

  -- 24.35 Factor congelado: 3 cajas de 12 aprobadas; como postgres la caja
  -- pasa a 24; recibir 3 cajas; 1 paquete; en otra orden, 6 und
  v_caso := '24.35';
  v_o35 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pc, 'c', 3, 'u', 'caja', 'precio', 1200)));
  v_o35b := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pc, 'c', 1, 'u', 'caja', 'precio', 1200)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o35, 'emitir') || ' ' || pg_temp.prueba_rls_com_accion(v_jm, v_o35b, 'emitir');
  update public.productos_conversiones set factor = 24 where producto_id = v_pc and unidad = 'caja';
  v_r35 := pg_temp.prueba_rls_com_recepcion(v_o35, jsonb_build_array(jsonb_build_object('n', 1, 'c', 3, 'u', 'caja')));
  v_r35b := pg_temp.prueba_rls_com_recepcion(v_o35, '[]'::jsonb);
  v := coalesce((select trim_scale(l.factor) || ' ' || trim_scale(l.cantidad_base) from public.compras_recepciones_lineas l where l.recepcion_id = v_r35), 'sin línea')
       || ' ' || pg_temp.prueba_rls_com_rec(v_jm, v_r35, 'publicar');
  v := v || coalesce((select ' ' || o.estado from public.compras_ordenes o where o.id = v_o35), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_como(null, format(
         'insert into public.compras_recepciones_lineas (recepcion_id, orden_linea_id, unidad, cantidad) values (%L, (select l.id from public.compras_ordenes_lineas l where l.orden_id = %L), ''paquete'', 1)',
         v_r35b, v_o35));
  v_r35c := pg_temp.prueba_rls_com_recepcion(v_o35b, jsonb_build_array(jsonb_build_object('n', 1, 'c', 6, 'u', 'und')));
  v := v || ' / ' || coalesce((select trim_scale(l.factor) || ' ' || trim_scale(l.cantidad_base) from public.compras_recepciones_lineas l where l.recepcion_id = v_r35c), 'sin línea');
  update public.productos_conversiones set factor = 12 where producto_id = v_pc and unidad = 'caja';
  v_cuadre := pg_temp.prueba_rls_com_cuadre();
  r := r || E'\n' || case when w = 'aprobada aprobada' and v = '12 36 publicada recibida / 23514 compras_unidad_recepcion / 1 6' and v_cuadre = v_cero then 'OK      ' else 'FALLA   ' end || '24.35 factor de la orden: 3 cajas con la caja a 24; 1 paquete; 6 und → factor 12 y 36, recibida / 23514 compras_unidad_recepcion / factor 1 y 6 · ' || v || ' · cuadre ' || v_cuadre;

  -- 24.36 Versión: emitir con una huella vieja tras cambiar un precio;
  -- aprobar con la huella de antes de devolver, editar y reemitir; aprobar
  -- sin versión; con la vigente
  v_caso := '24.36';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-apr']);
  v_o36 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  v_h := pg_temp.prueba_rls_com_como(v_jm, format('select public.compras_orden_huella(%L)', v_o36));
  w := pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes_lineas set precio_unitario = 12345.68 where orden_id = %L', v_o36));
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o36, 'emitir', null, v_h);
  v := v || coalesce((select ' ' || o.estado from public.compras_ordenes o where o.id = v_o36), '');
  perform pg_temp.prueba_rls_com_umbral('100000'::jsonb);
  w := w || ' ' || pg_temp.prueba_rls_com_accion(v_jm, v_o36, 'emitir');
  v_h := pg_temp.prueba_rls_com_como(v_ja, format('select public.compras_orden_huella(%L)', v_o36));
  w := w || ' ' || pg_temp.prueba_rls_com_accion(v_ja, v_o36, 'devolver', 'Prueba RLS devuelve')
       || ' ' || pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes set notas = ''Prueba RLS edita'' where id = %L', v_o36))
       || ' ' || pg_temp.prueba_rls_com_accion(v_jm, v_o36, 'emitir');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o36, 'aprobar', null, v_h);
  v := v || coalesce((select ' ' || o.estado from public.compras_ordenes o where o.id = v_o36), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o36, 'aprobar', null, 'nula')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o36, 'aprobar');
  perform pg_temp.prueba_rls_com_umbral(null);
  r := r || E'\n' || case when v = '40001 compras_version_cambio borrador / 40001 compras_version_cambio por_aprobar / 22023 compras_version / aprobada' then 'OK      ' else 'FALLA   ' end || '24.36 versión: emitir con huella vieja; aprobar con la de antes de devolver y reemitir; sin versión; vigente → 40001 compras_version_cambio ×2 sin cambiar / 22023 compras_version / aprobada · ' || v || ' (' || w || ')';

  -- 24.37 Autoaprobación por edición, con dos aprobadores: a) la admin crea,
  -- la miembro cambia un precio, la admin emite y la miembro aprueba; b) la
  -- admin crea y emite sin que la miembro la toque
  v_caso := '24.37';
  perform pg_temp.prueba_rls_com_umbral('100000'::jsonb);
  v_o37a := pg_temp.prueba_rls_com_orden(v_ja, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  w := pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes_lineas set precio_unitario = 12345.66 where orden_id = %L', v_o37a))
       || ' ' || pg_temp.prueba_rls_com_accion(v_ja, v_o37a, 'emitir');
  v := coalesce((select cardinality(o.autores)::text || ' ' || public.compras_aprobadores(o.autores)::text
                   from public.compras_ordenes o where o.id = v_o37a), 'sin fila')
       || ' ' || pg_temp.prueba_rls_com_accion(v_jm, v_o37a, 'aprobar');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') from public.compras_ordenes o where o.id = v_o37a), '');
  v_o37b := pg_temp.prueba_rls_com_orden(v_ja, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  w := w || ' ' || pg_temp.prueba_rls_com_accion(v_ja, v_o37b, 'emitir');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o37b, 'aprobar')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o37b, 'aprobar');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') from public.compras_ordenes o where o.id = v_o37b), '');
  r := r || E'\n' || case when v = '2 0 aprobada autoaprobada / 42501 compras_autoaprobacion / aprobada aprobador' then 'OK      ' else 'FALLA   ' end || '24.37 autoaprobación por edición: autores de a), aprobadores sin ellos, la miembro aprueba; en b) aprueba la admin autora y luego la miembro → 2 0 aprobada autoaprobada / 42501 compras_autoaprobacion / aprobada por aprobador · ' || v || ' (' || w || ')';

  -- 24.38 Aprobadores reales: la miembro solo con aprobar_compras (sin
  -- app_compras) no cuenta; la admin crea, emite y aprueba; la miembro
  -- intenta aprobar otra
  v_caso := '24.38';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-solo-apr']);
  v_o38a := pg_temp.prueba_rls_com_orden(v_ja, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  v_o38b := pg_temp.prueba_rls_com_orden(v_ja, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 10, 'precio', 12345.67)));
  w := pg_temp.prueba_rls_com_accion(v_ja, v_o38a, 'emitir') || ' ' || pg_temp.prueba_rls_com_accion(v_ja, v_o38b, 'emitir');
  v := public.compras_aprobadores('{}')::text || ' / ' || pg_temp.prueba_rls_com_accion(v_ja, v_o38a, 'aprobar');
  v := v || coalesce((select ' ' || coalesce(o.aprobacion, '-') from public.compras_ordenes o where o.id = v_o38a), '');
  v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o38b, 'aprobar');
  perform pg_temp.prueba_rls_com_umbral(null);
  r := r || E'\n' || case when w = 'por_aprobar por_aprobar' and v = '1 / aprobada autoaprobada / 42501 compras_sin_permiso' then 'OK      ' else 'FALLA   ' end || '24.38 aprobadores reales: aprobar_compras sin app_compras no cuenta; la admin aprueba lo suyo; la miembro aprueba → 1 / aprobada autoaprobada / 42501 compras_sin_permiso · ' || w || ' / ' || v;

  -- 24.41 Clase de la línea: una excluida y otra con IVA; cambiar la clase
  -- en la orden emitida
  v_caso := '24.41';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
  v_o41 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 1000, 'imp', 'iva_excluido'),
                                                                        jsonb_build_object('p', v_p1, 'c', 1, 'precio', 1000)));
  w := pg_temp.prueba_rls_com_accion(v_jm, v_o41, 'emitir');
  v := coalesce((select string_agg(k.impuesto || ':' || k.base::numeric(20, 2) || ':' || k.valor::numeric(20, 2), ',' order by k.impuesto)
                   from public.compras_ordenes_impuestos k where k.orden_id = v_o41), 'sin desglose');
  v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes_lineas set impuesto = ''prueba_rls_com_iva'' where orden_id = %L', v_o41));
  r := r || E'\n' || case when w = 'aprobada' and v = 'iva_excluido:1000.00:0.00,prueba_rls_com_iva:1000.00:190.00 / 0 filas' then 'OK      ' else 'FALLA   ' end || '24.41 clase por línea: desglose con la excluida y la de IVA; cambiar la clase emitida → las dos clases / 0 filas · ' || v;

  -- 24.42 Decimales en la unidad base: unidad de factor 0,5 sobre und;
  -- línea de 3 (1,5 und); de 4
  v_caso := '24.42';
  v_o42 := pg_temp.prueba_rls_com_orden(v_jm, v_t, '[]'::jsonb);
  v_l := gen_random_uuid();
  v := pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_ordenes_lineas (orden_id, producto_id, unidad, cantidad, precio_unitario) values (%L, %L, ''prueba_rls_com_media'', 3, 10)',
         v_o42, v_ph))
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format(
         'insert into public.compras_ordenes_lineas (id, orden_id, producto_id, unidad, cantidad, precio_unitario) values (%L, %L, %L, ''prueba_rls_com_media'', 4, 10)',
         v_l, v_o42, v_ph));
  v := v || coalesce((select ' ' || trim_scale(l.cantidad_base) from public.compras_ordenes_lineas l where l.id = v_l), ' sin fila');
  r := r || E'\n' || case when v = '23514 compras_decimales_base / entró 2' then 'OK      ' else 'FALLA   ' end || '24.42 unidad de factor 0,5 sobre und: 3 (1,5 und); 4 → 23514 compras_decimales_base / entró con cantidad base 2 · ' || v;

  -- 24.43 Comprobación 56 ante un desglose desalineado: como postgres,
  -- impuestos y total de la orden de 24.6 suben un centavo
  v_caso := '24.43';
  update public.compras_ordenes set impuestos = impuestos + 0.01, total = total + 0.01 where id = v_o5;
  select string_agg(coalesce(o.numero, o.id::text), ', ' order by o.numero) into v
    from public.compras_ordenes o
   where o.estado <> 'borrador'
     and o.impuestos is distinct from (select coalesce(sum(k.valor), 0) from public.compras_ordenes_impuestos k where k.orden_id = o.id);
  v := case when v is null then 'OK' else 'DIFIERE impuestos distinto de la suma del desglose: ' || v end;
  select o.numero into v_num from public.compras_ordenes o where o.id = v_o5;
  update public.compras_ordenes set impuestos = impuestos - 0.01, total = total - 0.01 where id = v_o5;
  r := r || E'\n' || case when v = 'DIFIERE impuestos distinto de la suma del desglose: ' || v_num then 'OK      ' else 'FALLA   ' end || '24.43 comprobación 56 con impuestos y total un centavo arriba → DIFIERE con el número de la orden · ' || v;

  -- 24.29 Módulo inactivo: la miembro con los cuatro permisos lee y emite
  v_caso := '24.29';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-apr', 'prueba-rls-com-rec']);
  update public.modulos_instalacion set activo = false where slug = 'compras';
  v := pg_temp.prueba_rls_com_como(v_jm, 'select count(*) from public.compras_ordenes')
       || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_e1, 'emitir');
  update public.modulos_instalacion set activo = true where slug = 'compras';
  r := r || E'\n' || case when v = '0 / 42501 compras_sin_permiso' then 'OK      ' else 'FALLA   ' end || '24.29 módulo inactivo: leer y emitir con los cuatro permisos → 0 filas / 42501 · ' || v;

  -- Casos del puente con Existencias: 24b y 29b aplicados, Existencias activo
  if not v_puente then
    r := r || E'\nOMITIDO 24.20 a 24.27, 24.39, 24.40, 24.44 y 24.45 · puente con Existencias · falta 24-inventario.sql, 24b-inventario-externa.sql o 29b-compras-inventario.sql';
  else
    update public.modulos_instalacion set activo = true where slug = 'inventario';

    -- 24.20 Recibir con Existencias: sin publicar_inventario; con él sin
    -- app_inventario; sin bodega; con los dos, 3 cajas de 99 999,99
    v_caso := '24.20';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
    v_o20 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pc, 'c', 3, 'u', 'caja', 'precio', 99999.99)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o20, 'emitir');
    v_r20 := pg_temp.prueba_rls_com_recepcion(v_o20, jsonb_build_array(jsonb_build_object('n', 1, 'c', 3, 'u', 'caja')), v_b);
    v_r20n := pg_temp.prueba_rls_com_recepcion(v_o20, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1, 'u', 'caja')));
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec']);
    v := pg_temp.prueba_rls_com_rec(v_jm, v_r20, 'publicar');
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec', 'prueba-rls-com-pub']);
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r20, 'publicar');
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec', 'prueba-rls-com-inv']);
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r20n, 'publicar');
    select count(*) into v_n from public.audit_log a
     where a.action = 'estados.transicion' and a.entity_id in (v_r20::text, v_o20::text);
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r20, 'publicar');
    select k.entrada_id into v_e from public.compras_recepciones k where k.id = v_r20;
    v := v || coalesce((select ' ' || d.tipo || ' ' || d.origen || ' ' || d.creado_via || case when d.origen_id = v_r20 then ' propia' else ' ajena' end
                               || ' ' || d.estado
                          from public.inventario_documentos d where d.id = v_e), ' sin entrada')
         || coalesce((select ' ' || trim_scale(sum(l.cantidad_base)) || ' ' || trim_scale(min(c.costo_unitario))
                        from public.inventario_lineas l join public.inventario_lineas_costos c on c.linea_id = l.id where l.documento_id = v_e), '')
         || coalesce((select ' ' || trim_scale(sum(x.valor))
                        from public.inventario_movimientos m join public.inventario_movimientos_valor x on x.movimiento_id = m.id
                       where m.documento_id = v_e), '')
         || ' ' || ((select count(*) from public.audit_log a
                      where a.action = 'estados.transicion' and a.entity_id in (v_r20::text, v_o20::text, v_e::text)) - v_n);
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when w = 'aprobada' and v = '42501 compras_sin_permiso_existencias / 42501 compras_sin_permiso_existencias / 23514 compras_sin_bodega / publicada entrada compras regla propia publicado 36 8333.3325 299999.97 3' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.20 recibir con Existencias: sin publicar_inventario; sin app_inventario; sin bodega; con los dos, 3 cajas de 99 999,99 → 42501 compras_sin_permiso_existencias ×2 / 23514 compras_sin_bodega / entrada EN de compras por regla, 36 und a 8 333,3325, valor 299 999,97 y tres transiciones · ' || v || ' · cuadre ' || v_cuadre;

    -- 24.25 Desactivar Existencias con la recepción de 24.20 publicada;
    -- anularla (es la primera parte de 24.23) y desactivar; reactivar
    v_caso := '24.25';
    perform set_config('request.jwt.claims', '', true);
    begin
      update public.modulos_instalacion set activo = false where slug = 'inventario';
      v := 'desactivó';
    exception when others then
      get stacked diagnostics w = pg_exception_hint;
      v := rtrim(sqlstate || ' ' || coalesce(w, ''));
    end;
    v := v || coalesce((select case when m.activo then ' activo' else ' inactivo' end from public.modulos_instalacion m where m.slug = 'inventario'), '');
    v_23a := pg_temp.prueba_rls_com_rec(v_jm, v_r20, 'anular', 'Prueba RLS anula la recepción');
    v_23a := v_23a || coalesce((select ' ' || trim_scale(l.cantidad_recibida_base) || ' ' || o.estado
                                  from public.compras_ordenes_lineas l join public.compras_ordenes o on o.id = l.orden_id where l.orden_id = v_o20), '')
             || coalesce((select ' ' || d.estado from public.inventario_documentos d where d.id = v_e), '');
    begin
      update public.modulos_instalacion set activo = false where slug = 'inventario';
      v := v || ' / desactivó';
    exception when others then
      get stacked diagnostics w = pg_exception_hint;
      v := v || ' / ' || rtrim(sqlstate || ' ' || coalesce(w, ''));
    end;
    update public.modulos_instalacion set activo = true where slug = 'inventario';
    v := v || coalesce((select case when m.activo then ' / activo' else ' / inactivo' end from public.modulos_instalacion m where m.slug = 'inventario'), '');
    r := r || E'\n' || case when v = '23514 compras_existencias_vinculadas activo / desactivó / activo' then 'OK      ' else 'FALLA   ' end || '24.25 desactivar Existencias con una recepción que lo movió; anularla y desactivar; reactivar → 23514 compras_existencias_vinculadas y sigue activo / desactivó / activo · ' || v;

    -- 24.21 Recepción con un bien y un servicio; recepción solo del servicio
    v_caso := '24.21';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit', 'prueba-rls-com-rec', 'prueba-rls-com-inv']);
    v_o21 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 2, 'precio', 10),
                                                                          jsonb_build_object('p', v_pv, 'c', 2, 'precio', 50)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o21, 'emitir');
    v_r21a := pg_temp.prueba_rls_com_recepcion(v_o21, jsonb_build_array(jsonb_build_object('n', 1, 'c', 2), jsonb_build_object('n', 2, 'c', 1)), v_b);
    v_r21b := pg_temp.prueba_rls_com_recepcion(v_o21, jsonb_build_array(jsonb_build_object('n', 2, 'c', 1)), v_b);
    v := pg_temp.prueba_rls_com_rec(v_jm, v_r21a, 'publicar');
    v := v || ' ' || (select count(*) from public.inventario_lineas l
                       where l.documento_id = (select k.entrada_id from public.compras_recepciones k where k.id = v_r21a));
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r21b, 'publicar');
    v := v || coalesce((select case when k.mueve_existencias then ' mueve' else ' no mueve' end || case when k.entrada_id is null then ' sin entrada' else ' con entrada' end
                          from public.compras_recepciones k where k.id = v_r21b), '');
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when w = 'aprobada' and v = 'publicada 1 / publicada no mueve sin entrada' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.21 bien y servicio; solo servicio → la entrada lleva solo el bien / sin entrada ni movimiento · ' || v || ' · cuadre ' || v_cuadre;

    -- 24.22 Lote: sin lote; con «l-7» y vencimiento; serie en dos líneas de 1
    v_caso := '24.22';
    v_o22 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_pl, 'c', 5, 'precio', 10),
                                                                          jsonb_build_object('p', v_ps, 'c', 2, 'precio', 100)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o22, 'emitir');
    v_r22a := pg_temp.prueba_rls_com_recepcion(v_o22, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1)), v_b);
    v_r22b := pg_temp.prueba_rls_com_recepcion(v_o22, jsonb_build_array(jsonb_build_object('n', 1, 'c', 2, 'lote', 'l-7', 'vence', v_hoy + 30)), v_b);
    v_r22c := pg_temp.prueba_rls_com_recepcion(v_o22, jsonb_build_array(jsonb_build_object('n', 2, 'c', 1, 'lote', 's-1'),
                                                                         jsonb_build_object('n', 2, 'c', 1, 'lote', 's-2')), v_b);
    v := pg_temp.prueba_rls_com_rec(v_jm, v_r22a, 'publicar');
    v := v || ' ' || (select trim_scale(sum(l.cantidad_recibida_base)) from public.compras_ordenes_lineas l where l.orden_id = v_o22);
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r22b, 'publicar');
    v := v || coalesce((select ' ' || lo.codigo from public.inventario_lotes lo where lo.producto_id = v_pl and lo.codigo = 'L-7'), ' sin lote');
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r22c, 'publicar');
    v := v || ' ' || (select count(*) from public.inventario_lotes lo where lo.producto_id = v_ps and lo.codigo in ('S-1', 'S-2'));
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when w = 'aprobada' and v = '23514 inventario_lote_requerido 0 / publicada L-7 / publicada 2' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.22 lote que falta; lote l-7 con vencimiento; serie en dos líneas → 23514 inventario_lote_requerido sin cambio en Compras / lote L-7 / dos series · ' || v || ' · cuadre ' || v_cuadre;

    -- 24.23 Anular la recepción de 24.20 sin salidas (en 24.25); publicar
    -- otra, sacar la mercancía con una salida de Existencias y anularla
    v_caso := '24.23';
    v_o23 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 5, 'precio', 10)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o23, 'emitir');
    v_r23 := pg_temp.prueba_rls_com_recepcion(v_o23, jsonb_build_array(jsonb_build_object('n', 1, 'c', 5)), v_b);
    v := pg_temp.prueba_rls_com_rec(v_jm, v_r23, 'publicar');
    insert into public.inventario_documentos (tipo, bodega_id) values ('salida', v_b) returning id into v_d;
    insert into public.inventario_lineas (documento_id, orden, producto_id, cantidad) values (v_d, 1, v_p1, 5);
    v := v || ' ' || pg_temp.prueba_rls_com_como(v_jm, format('select ''salió'' from public.inventario_publicar(%L)', v_d));
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r23, 'anular', 'Prueba RLS anula la recepción');
    v := v || coalesce((select ' ' || k.estado from public.compras_recepciones k where k.id = v_r23), '');
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when v_23a = 'anulada 0 aprobada anulado' and v = 'publicada salió / 23514 inventario_sin_existencias publicada' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.23 anular la de 24.20 sin salidas; otra con su mercancía ya fuera → reverso, recibido 0, aprobada, entrada anulada / 23514 inventario_sin_existencias y sigue publicada · ' || v_23a || ' / ' || v || ' · cuadre ' || v_cuadre;

    -- 24.24 Guarda de la entrada externa, como la miembro con app_inventario
    -- y publicar_inventario: a) inventario_anular; b) con una variable de
    -- sesión; c) las dos externas directas; d) con una homónima fuera de
    -- public, por Compras; e) sin ella
    v_caso := '24.24';
    select k.entrada_id into v_e from public.compras_recepciones k where k.id = v_r21a;
    v := 'a ' || pg_temp.prueba_rls_com_como(v_jm, format('select ''anuló'' from public.inventario_anular(%L, ''Prueba RLS anula'')', v_e));
    w := pg_temp.prueba_rls_com_como(v_jm, format('select set_config(''inventario.anular_externa'', %L, true)', v_e));
    v := v || ' / b ' || pg_temp.prueba_rls_com_como(v_jm, format('select ''anuló'' from public.inventario_anular(%L, ''Prueba RLS anula'')', v_e));
    v := v || coalesce((select ' ' || d.estado from public.inventario_documentos d where d.id = v_e), '');
    v := v || ' / c ' || pg_temp.prueba_rls_com_como(v_jm, format(
           'select public.inventario_entrada_externa(''compras'', %L, %L, %L, ''[]''::jsonb)', gen_random_uuid(), v_b, v_hoy))
         || ' ' || pg_temp.prueba_rls_com_como(v_jm, format(
           'select ''anuló'' from public.inventario_anular_externa(''compras'', %L, ''Prueba RLS anula'')', v_r21a));
    execute 'create schema prueba_rls_com';
    execute 'create function prueba_rls_com.inventario_anular_externa(text, uuid, text) returns void language sql as $g$ select $g$';
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      perform public.compras_recepcion_cambiar(v_r21a, 'anular', 'Prueba RLS anula');
      w := 'anuló';
    exception when others then
      get stacked diagnostics v_x = message_text, w = pg_exception_hint;
      w := rtrim(sqlstate || ' ' || coalesce(w, '')) || case when position('sin paso' in v_x) > 0 then ' sin paso' else ' con paso' end;
    end;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    v := v || ' / d ' || w || coalesce((select ' ' || k.estado from public.compras_recepciones k where k.id = v_r21a), '');
    execute 'drop function prueba_rls_com.inventario_anular_externa(text, uuid, text)';
    execute 'drop schema prueba_rls_com';
    v := v || ' / e ' || pg_temp.prueba_rls_com_rec(v_jm, v_r21a, 'anular', 'Prueba RLS anula');
    v := v || coalesce((select ' ' || d.estado from public.inventario_documentos d where d.id = v_e), '');
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when v = 'a 42501 inventario_origen_externo / b 42501 inventario_origen_externo publicado / c 42501 42501 / d 42501 inventario_origen_externo sin paso publicada / e anulada anulado' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.24 guarda de la entrada externa: inventario_anular; con set_config; externas directas; homónima fuera de public; sin ella → 42501 inventario_origen_externo / el mismo y sigue publicado / sin privilegio ×2 / 42501 sin paso y sigue publicada / anulada con reverso · ' || v || ' · cuadre ' || v_cuadre;

    -- 24.26 Sin la llave de la bodega (drop en una subtransacción que se
    -- deshace): publicar
    v_caso := '24.26';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit', 'prueba-rls-com-rec', 'prueba-rls-com-inv']);
    v_o26 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o26, 'emitir');
    v_r26 := pg_temp.prueba_rls_com_recepcion(v_o26, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1)), v_b);
    begin
      alter table public.compras_recepciones drop constraint compras_recepciones_bodega_id_fkey;
      v := pg_temp.prueba_rls_com_rec(v_jm, v_r26, 'publicar');
      raise exception 'deshacer' using errcode = 'PPSIM';
    exception
      when sqlstate 'PPSIM' then null;
      when others then v := 'preparación ' || sqlstate || ' ' || sqlerrm;
    end;
    r := r || E'\n' || case when v = '55000 compras_puente_pendiente' then 'OK      ' else 'FALLA   ' end || '24.26 sin la llave del puente: publicar → 55000 compras_puente_pendiente · ' || v;

    -- 24.39 bodega_id sin puente (en una subtransacción que se deshace):
    -- bodega inventada; sin bodega; con la llave restaurada, una interna
    v_caso := '24.39';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec']);
    v_r39 := gen_random_uuid();
    begin
      alter table public.compras_recepciones drop constraint compras_recepciones_bodega_id_fkey;
      v := pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_recepciones (orden_id, bodega_id) values (%L, %L)', v_o26, gen_random_uuid()))
           || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('insert into public.compras_recepciones (id, orden_id) values (%L, %L)', v_r39, v_o26));
      alter table public.compras_recepciones add constraint compras_recepciones_bodega_id_fkey
        foreign key (bodega_id) references public.inventario_bodegas (id) on delete restrict;
      v := v || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_recepciones set bodega_id = %L where id = %L', v_b, v_r39));
      raise exception 'deshacer' using errcode = 'PPSIM';
    exception
      when sqlstate 'PPSIM' then null;
      when others then v := 'preparación ' || sqlstate || ' ' || sqlerrm;
    end;
    r := r || E'\n' || case when v = '23514 compras_bodega_sin_puente / entró / 1 filas' then 'OK      ' else 'FALLA   ' end || '24.39 sin la llave del puente: bodega inventada; sin bodega; con la llave, una interna → 23514 compras_bodega_sin_puente / entró / 1 fila · ' || v;

    -- 24.27 Idempotencia de la entrada externa por la ruta autorizada: una
    -- definer de prueba creada en la transacción que la llama; dos veces
    -- con el mismo origen; después, la miembro sin app_inventario publica
    v_caso := '24.27';
    execute format('create function public.prueba_rls_com_entrada(p_id uuid) returns uuid language sql security definer set search_path = public, pg_temp as $g$ select public.inventario_entrada_externa(''compras'', p_id, %L::uuid, %L::date, %L::jsonb, ''Prueba RLS'') $g$',
                   v_b, v_hoy, jsonb_build_array(jsonb_build_object('producto_id', v_p1, 'unidad', 'und', 'cantidad', 1, 'costo_unitario', 10))::text);
    execute 'revoke execute on function public.prueba_rls_com_entrada(uuid) from public, anon';
    execute 'grant execute on function public.prueba_rls_com_entrada(uuid) to authenticated';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-inv']);
    v := pg_temp.prueba_rls_com_como(v_jm, format('select public.prueba_rls_com_entrada(%L)::text', v_ext));
    w := pg_temp.prueba_rls_com_como(v_jm, format('select public.prueba_rls_com_entrada(%L)::text', v_ext));
    v := case when v = w and v ~ '^[0-9a-f-]{36}$' then 'mismo' else 'distinto ' || v || ' ' || w end
         || ' ' || (select count(*) from public.inventario_documentos d where d.origen = 'compras' and d.origen_id = v_ext)
         || ' ' || (select count(*) from public.audit_log a
                     where a.action = 'estados.transicion' and a.user_id = v_miembro
                       and a.entity_id = (select d.id::text from public.inventario_documentos d where d.origen = 'compras' and d.origen_id = v_ext));
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
    v_o27 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o27, 'emitir');
    v_r27 := pg_temp.prueba_rls_com_recepcion(v_o27, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1)), v_b);
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec', 'prueba-rls-com-pub']);
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r27, 'publicar');
    r := r || E'\n' || case when v = 'mismo 1 1 / 42501 compras_sin_permiso_existencias' then 'OK      ' else 'FALLA   ' end || '24.27 idempotencia por una definer de prueba: dos llamadas con el mismo origen; sin app_inventario publica → el mismo id, un documento y una transición del miembro / 42501 compras_sin_permiso_existencias · ' || v;

    -- 24.40 Moneda al recibir: orden emitida en la moneda base; como
    -- postgres la moneda base cambia; publicar con Existencias
    v_caso := '24.40';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
    v_o40 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o40, 'emitir');
    v_r40 := pg_temp.prueba_rls_com_recepcion(v_o40, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1)), v_b);
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec', 'prueba-rls-com-inv']);
    update public.instalacion set moneda_base = v_otra where id = 1;
    v := pg_temp.prueba_rls_com_rec(v_jm, v_r40, 'publicar');
    update public.instalacion set moneda_base = v_moneda where id = 1;
    v := v || coalesce((select ' ' || k.estado from public.compras_recepciones k where k.id = v_r40), '');
    r := r || E'\n' || case when w = 'aprobada' and v = '23514 compras_moneda borrador' then 'OK      ' else 'FALLA   ' end || '24.40 moneda base cambiada después de emitir: publicar con Existencias → 23514 compras_moneda y sigue en borrador · ' || v;

    -- 24.44 Fecha cerrada con Existencias: orden de hace 20 días y recepción
    -- de hace 15; con el periodo cerrado, publicar; reabierto, publicar;
    -- cerrado otra vez, anular. Ningún rechazo deja rastro en la recepción,
    -- la orden ni Existencias. La recepción queda publicada para 24.45
    v_caso := '24.44';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit']);
    v_o44 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 2, 'precio', 10)), v_hoy - 20);
    w := pg_temp.prueba_rls_com_accion(v_jm, v_o44, 'emitir');
    v_r44 := pg_temp.prueba_rls_com_recepcion(v_o44, jsonb_build_array(jsonb_build_object('n', 1, 'c', 2)), v_b, v_hoy - 15);
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec', 'prueba-rls-com-inv']);
    select count(*) into v_n from public.inventario_movimientos;
    insert into public.bloqueos (fecha, motivo) values (v_hoy - 10, 'Prueba RLS cierra para 24.44');
    v := pg_temp.prueba_rls_com_rec(v_jm, v_r44, 'publicar');
    v := v || coalesce((select ' ' || k.estado || case when k.numero is null then ' sin número' else ' con número' end
                               || case when k.entrada_id is null then ' sin entrada' else ' con entrada' end
                          from public.compras_recepciones k where k.id = v_r44), '')
         || ' ' || (select count(*) from public.inventario_documentos d where d.origen = 'compras' and d.origen_id = v_r44)
         || ' ' || ((select count(*) from public.inventario_movimientos) - v_n)
         || coalesce((select ' ' || trim_scale(l.cantidad_recibida_base) || ' ' || o.estado
                        from public.compras_ordenes_lineas l join public.compras_ordenes o on o.id = l.orden_id where l.orden_id = v_o44), '');
    insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre para la simulación');
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r44, 'publicar');
    select k.entrada_id into v_e from public.compras_recepciones k where k.id = v_r44;
    v := v || coalesce((select ' ' || d.estado from public.inventario_documentos d where d.id = v_e), ' sin entrada');
    select count(*) into v_n from public.inventario_movimientos;
    insert into public.bloqueos (fecha, motivo) values (v_hoy - 10, 'Prueba RLS cierra para 24.44');
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r44, 'anular', 'Prueba RLS anula la recepción');
    insert into public.bloqueos (fecha, motivo) values ('2000-01-01', 'Prueba RLS reabre para la simulación');
    v := v || coalesce((select ' ' || k.estado from public.compras_recepciones k where k.id = v_r44), '')
         || coalesce((select ' ' || d.estado from public.inventario_documentos d where d.id = v_e), '')
         || ' ' || ((select count(*) from public.inventario_movimientos) - v_n)
         || coalesce((select ' ' || trim_scale(l.cantidad_recibida_base) || ' ' || o.estado
                        from public.compras_ordenes_lineas l join public.compras_ordenes o on o.id = l.orden_id where l.orden_id = v_o44), '');
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when w = 'aprobada' and v = '23514 bloqueo_periodo borrador sin número sin entrada 0 0 0 aprobada / publicada publicado / 23514 bloqueo_periodo publicada publicado 0 2 recibida' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.44 fecha cerrada con Existencias: publicar; reabierto, publicar; cerrado, anular → 23514 bloqueo_periodo en borrador sin número, entrada ni movimientos, orden aprobada sin recibido / publicada con su entrada / 23514 bloqueo_periodo y todo sigue publicado, sin movimientos, orden recibida · ' || w || ' / ' || v || ' · cuadre ' || v_cuadre;

    -- 24.45 Variantes de la pila ante la guarda de 24b, como la miembro con
    -- recibir_compras, app_inventario y publicar_inventario, sobre la
    -- entrada de 24.44. Todo en una subtransacción que se deshace y cada
    -- variante en la suya: a) definer que llama a la externa por SQL
    -- dinámico; b) definer que la llama con comentarios en la sentencia y
    -- fuera de ella; c) definer que va directo a inventario_aplicar con la
    -- firma de la externa en un comentario de la sentencia (antes de O16d
    -- casaba con la pila); d) homónima en public con firma (text, uuid);
    -- e) homónima en public con firma (text, uuid, text, text). Las dos
    -- homónimas ya existen durante a) y b)
    v_caso := '24.45';
    perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-rec', 'prueba-rls-com-inv']);
    begin
      -- Corre p_sql con la sesión de p_claims, relee el estado del
      -- documento p_doc en otra sentencia y deshace los dos
      create function pg_temp.prueba_rls_com_deshecho(p_claims text, p_sql text, p_doc uuid) returns text language plpgsql as $f$
      declare
        v text;
      begin
        begin
          v := pg_temp.prueba_rls_com_como(p_claims, p_sql);
          v := v || coalesce((select ' ' || d.estado from public.inventario_documentos d where d.id = p_doc), ' sin documento');
          raise exception 'deshacer' using errcode = 'PPSIM';
        exception when sqlstate 'PPSIM' then null;
        end;
        return v;
      end;
      $f$;
      create function public.prueba_rls_com_anula_din(p_id uuid) returns text language plpgsql security definer
        set search_path = public, pg_temp as $g$
      begin
        execute format('select public.inventario_anular_externa(%L, %L, %L)', 'compras', p_id, 'Prueba RLS anula por SQL dinámico');
        return 'anuló';
      end;
      $g$;
      create function public.prueba_rls_com_anula_com(p_id uuid) returns text language plpgsql security definer
        set search_path = public, pg_temp as $g$
      begin
        -- Nombra inventario_anular_externa(text,uuid,text) line 1 at PERFORM fuera de la sentencia
        perform public.inventario_anular_externa('compras', p_id,
          /* "inventario_aplicar(uuid,boolean,text)" */ 'Prueba RLS anula con comentarios');
        return 'anuló';
      end;
      $g$;
      create function public.prueba_rls_com_anula_falsa(p_id uuid) returns text language plpgsql security definer
        set search_path = public, pg_temp as $g$
      declare
        v_doc uuid;
      begin
        select d.id into v_doc from public.inventario_documentos d
         where d.origen = 'compras' and d.origen_id = p_id and d.estado = 'publicado';
        perform public.inventario_aplicar(v_doc, true,
          -- inventario_anular_externa(text,uuid,text) line 1 at PERFORM
          'Prueba RLS anula sin la externa');
        return 'anuló';
      end;
      $g$;
      create function public.inventario_anular_externa(p_origen text, p_origen_id uuid) returns void language plpgsql security definer
        set search_path = public, pg_temp as $g$
      begin
        perform public.inventario_aplicar((select d.id from public.inventario_documentos d
                                            where d.origen = p_origen and d.origen_id = p_origen_id and d.estado = 'publicado'),
                                          true, 'Prueba RLS homónima de dos argumentos');
      end;
      $g$;
      create function public.inventario_anular_externa(p_origen text, p_origen_id uuid, p_motivo text, p_extra text) returns void
        language plpgsql security definer set search_path = public, pg_temp as $g$
      begin
        perform public.inventario_aplicar((select d.id from public.inventario_documentos d
                                            where d.origen = p_origen and d.origen_id = p_origen_id and d.estado = 'publicado'),
                                          true, p_motivo);
      end;
      $g$;
      grant execute on function public.prueba_rls_com_anula_din(uuid), public.prueba_rls_com_anula_com(uuid),
        public.prueba_rls_com_anula_falsa(uuid), public.inventario_anular_externa(text, uuid),
        public.inventario_anular_externa(text, uuid, text, text) to authenticated;
      v := 'a ' || pg_temp.prueba_rls_com_deshecho(v_jm, format('select public.prueba_rls_com_anula_din(%L)', v_r44), v_e);
      v := v || ' / b ' || pg_temp.prueba_rls_com_deshecho(v_jm, format('select public.prueba_rls_com_anula_com(%L)', v_r44), v_e);
      v := v || ' / c ' || pg_temp.prueba_rls_com_deshecho(v_jm, format('select public.prueba_rls_com_anula_falsa(%L)', v_r44), v_e);
      v := v || ' / d ' || pg_temp.prueba_rls_com_deshecho(v_jm, format(
             'select ''anuló'' from public.inventario_anular_externa(''compras'', %L::uuid)', v_r44), v_e);
      v := v || ' / e ' || pg_temp.prueba_rls_com_deshecho(v_jm, format(
             'select ''anuló'' from public.inventario_anular_externa(''compras'', %L::uuid, ''Prueba RLS homónima'', ''x'')', v_r44), v_e);
      raise exception 'deshacer' using errcode = 'PPSIM';
    exception
      when sqlstate 'PPSIM' then null;
      when others then v := 'preparación ' || sqlstate || ' ' || sqlerrm;
    end;
    v := v || coalesce((select ' / ' || d.estado from public.inventario_documentos d where d.id = v_e), ' / sin entrada')
         || ' ' || (select count(*) from pg_catalog.pg_proc p where p.proname = 'inventario_anular_externa');
    v_cuadre := pg_temp.prueba_rls_com_cuadre();
    r := r || E'\n' || case when v = 'a anuló anulado / b anuló anulado / c 42501 inventario_origen_externo publicado / d 42501 inventario_origen_externo publicado / e 42501 inventario_origen_externo publicado / publicado 1' and v_cuadre = '0/0 0/0/0/0' then 'OK      ' else 'FALLA   ' end || '24.45 variantes de la pila: externa por SQL dinámico; externa con comentarios; directa con la firma en un comentario; homónimas en public (text, uuid) y (text, uuid, text, text) → anulado ×2 / 42501 inventario_origen_externo ×3 y sigue publicado; al deshacer, publicado y una sola externa · ' || v || ' · cuadre ' || v_cuadre;
  end if;

  -- 24.32 Tope: emitir una orden de 500 líneas; publicar una recepción de
  -- 500 líneas (con Existencias si el puente está), como authenticated
  v_caso := '24.32';
  perform set_config('request.jwt.claims', '', true);
  update public.modulos_instalacion set activo = v_puente where slug = 'inventario';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-edit', 'prueba-rls-com-rec', 'prueba-rls-com-inv']);
  -- La orden y la recepción se preparan como postgres, cada una en su
  -- subbloque: la recepción solo entra si la emisión salió, y un error de
  -- preparación queda en la línea del caso
  w := '';
  begin
    insert into public.compras_ordenes (id, tercero_id) values (v_o32, v_t);
    insert into public.compras_ordenes_lineas (orden_id, orden, producto_id, cantidad, precio_unitario)
    select v_o32, g, v_p1, 1, 1 from generate_series(1, 500) g;
  exception when others then
    get stacked diagnostics v_x = pg_exception_hint;
    w := ' (orden no preparada: ' || rtrim(sqlstate || ' ' || coalesce(v_x, '')) || ')';
  end;
  select coalesce((select substr(o, char_length('statement_timeout=') + 1)
                     from pg_catalog.pg_roles x, unnest(x.rolconfig) o
                    where x.rolname = 'authenticated' and o like 'statement_timeout=%'), 'sin tope')
    into v_tope;
  v_t0 := clock_timestamp();
  v := pg_temp.prueba_rls_com_accion(v_jm, v_o32, 'emitir');
  v_ms := (extract(epoch from clock_timestamp() - v_t0) * 1000)::int;
  begin
    insert into public.compras_recepciones (id, orden_id, bodega_id) values (v_r32, v_o32, case when v_puente then v_b end);
    insert into public.compras_recepciones_lineas (recepcion_id, orden_linea_id, orden, cantidad)
    select v_r32, l.id, l.orden, 1 from public.compras_ordenes_lineas l where l.orden_id = v_o32;
  exception when others then
    get stacked diagnostics v_x = pg_exception_hint;
    w := w || ' (recepción no preparada: ' || rtrim(sqlstate || ' ' || coalesce(v_x, '')) || ')';
  end;
  v_t0 := clock_timestamp();
  v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r32, 'publicar');
  v_ms2 := (extract(epoch from clock_timestamp() - v_t0) * 1000)::int;
  v := v || coalesce((select ' ' || coalesce(k.mueve_existencias::text, 'nulo') from public.compras_recepciones k where k.id = v_r32), '');
  v_cuadre := pg_temp.prueba_rls_com_cuadre();
  r := r || E'\n' || case when w = '' and v = 'aprobada / publicada ' || v_puente::text and v_ms < 4000 and v_ms2 < 6000
                               and v_cuadre = v_cero then 'OK      ' else 'FALLA   ' end || '24.32 tope de 500 líneas: emitir en menos de 4 s; publicar en menos de 6 s (con Existencias: ' || v_puente::text || ') → aprobada / publicada · ' || v || w || ' en ' || v_ms || ' y ' || v_ms2 || ' ms (statement_timeout de authenticated: ' || v_tope || ') · cuadre ' || v_cuadre;

  -- 24.33 Freno de la auditoría (02b): con el tope de 300 lleno, emitir y
  -- publicar dejan sus transiciones
  v_caso := '24.33';
  if to_regprocedure('public.audit_log_freno()') is null then
    r := r || E'\nOMITIDO 24.33 freno de la auditoría · falta 02b-auditoria-freno.sql';
  else
    delete from public.api_rate_limits where clave = 'audit:' || v_miembro::text;
    perform set_config('request.jwt.claims', v_jm, true);
    set local role authenticated;
    begin
      for i in 1..300 loop
        insert into public.audit_log (user_id, action) values (v_miembro, 'prueba.freno.compras');
      end loop;
      v := 'lleno';
    exception when others then v := sqlstate;
    end;
    reset role;
    v := v || ' ' || pg_temp.prueba_rls_com_como(v_jm, format(
                       'insert into public.audit_log (user_id, action) values (%L, ''prueba.freno.compras'')', v_miembro));
    select count(*) into v_n from public.audit_log a where a.user_id = v_miembro and a.action = 'estados.transicion';
    v_o33 := pg_temp.prueba_rls_com_orden(v_jm, v_t, jsonb_build_array(jsonb_build_object('p', v_p1, 'c', 1, 'precio', 10)));
    v := v || ' / ' || pg_temp.prueba_rls_com_accion(v_jm, v_o33, 'emitir');
    v_r33 := pg_temp.prueba_rls_com_recepcion(v_o33, jsonb_build_array(jsonb_build_object('n', 1, 'c', 1)), case when v_puente then v_b end);
    v := v || ' / ' || pg_temp.prueba_rls_com_rec(v_jm, v_r33, 'publicar');
    v := v || ' / ' || ((select count(*) from public.audit_log a where a.user_id = v_miembro and a.action = 'estados.transicion') - v_n);
    r := r || E'\n' || case when v = 'lleno 42501 auditoria_limite / aprobada / publicada / ' || case when v_puente then '4' else '3' end then 'OK      ' else 'FALLA   ' end || '24.33 tope de auditoría lleno: la 301, emitir y publicar → 42501 auditoria_limite / aprobada / publicada / sus transiciones · ' || v;
  end if;

  -- 24.30 anon: las cinco tablas y las funciones de la API
  v_caso := '24.30';
  v_n := 0;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  foreach v_x in array array['compras_ordenes', 'compras_ordenes_lineas', 'compras_ordenes_impuestos', 'compras_recepciones',
                             'compras_recepciones_lineas'] loop
    begin
      execute format('select count(*) from public.%I', v_x) into v_m;
      v_n := v_n + 1;
    exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
    end;
  end loop;
  foreach v_x in array array[format('select public.compras_orden_cambiar(%L, ''emitir'', ''x'')', v_e1),
                             format('select public.compras_recepcion_cambiar(%L, ''publicar'')', v_r14),
                             format('select count(*) from public.compras_orden_desglose(%L)', v_o5),
                             format('select public.compras_orden_huella(%L)', v_o5),
                             'select count(*) from public.compras_ordenes_buscar()',
                             format('select count(*) from public.compras_pendiente(%L)', v_o5)] loop
    begin
      execute v_x;
      v_n := v_n + 1;
    exception when sqlstate '42501' then null; when others then v_n := v_n + 1;
    end;
  end loop;
  reset role;
  r := r || E'\n' || case when v_n = 0 then 'OK      ' else 'FALLA   ' end || '24.30 anon lee las cinco tablas y ejecuta las seis funciones de la API → 0 sin 42501 · ' || v_n;

  -- 24.31 Privilegios efectivos de cada función compras_% y de las tres de
  -- 24b: sin PUBLIC; las de la API por authenticated y no por anon; las
  -- demás por ninguno de anon, authenticated y service_role
  v_caso := '24.31';
  select string_agg(p.proname, ', ' order by p.proname) into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and (p.proname like 'compras\_%' or p.proname in ('inventario_entrada_externa', 'inventario_anular_externa', 'inventario_externa_guardia'))
     and (exists (select 1 from pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
                   where a.grantee = 0 and a.privilege_type = 'EXECUTE')
          or has_function_privilege('anon', p.oid, 'execute')
          or (p.proname in ('compras_orden_cambiar', 'compras_recepcion_cambiar', 'compras_orden_desglose', 'compras_orden_huella',
                            'compras_ordenes_buscar', 'compras_pendiente')
              and not has_function_privilege('authenticated', p.oid, 'execute'))
          or (p.proname not in ('compras_orden_cambiar', 'compras_recepcion_cambiar', 'compras_orden_desglose', 'compras_orden_huella',
                                'compras_ordenes_buscar', 'compras_pendiente')
              and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute'))));
  r := r || E'\n' || case when v is null then 'OK      ' else 'FALLA   ' end || '24.31 privilegios de cada función de Compras y de 24b → cada una con exactamente los roles previstos · ' || coalesce(v, 'todas');

  -- 24.2 Con app_compras: lee las cinco tablas, no crea ni cambia
  v_caso := '24.2';
  perform pg_temp.prueba_rls_com_rol(v_miembro, array['prueba-rls-com-ver']);
  v_n := 0;
  foreach v_x in array array['compras_ordenes', 'compras_ordenes_lineas', 'compras_ordenes_impuestos', 'compras_recepciones',
                             'compras_recepciones_lineas'] loop
    if pg_temp.prueba_rls_com_como(v_jm, format('select count(*) from public.%I', v_x)) ~ '^[1-9][0-9]*$' then
      v_n := v_n + 1;
    end if;
  end loop;
  v := 'lee ×' || v_n
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, 'insert into public.compras_ordenes (fecha) values (null)')
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('update public.compras_ordenes set referencia = ''Prueba'' where id = %L', v_e1));
  r := r || E'\n' || case when v = 'lee ×5 / 42501 / 0 filas' then 'OK      ' else 'FALLA   ' end || '24.2  con app_compras: lee las cinco tablas, inserta una orden y cambia una referencia → lee ×5 / 42501 / 0 filas · ' || v;

  -- 24.1 Solo miembro (sin roles de prueba), con el módulo activo y filas en
  -- todo: no lee, no crea y no llama las dos funciones
  v_caso := '24.1';
  perform pg_temp.prueba_rls_com_rol(v_miembro, null);
  v_n := 0;
  foreach v_x in array array['compras_ordenes', 'compras_ordenes_lineas', 'compras_ordenes_impuestos', 'compras_recepciones',
                             'compras_recepciones_lineas'] loop
    w := pg_temp.prueba_rls_com_como(v_jm, format('select count(*) from public.%I', v_x));
    v_n := v_n + case when w ~ '^[0-9]+$' then w::int else 1000 end;
  end loop;
  v := v_n || ' filas / ' || pg_temp.prueba_rls_com_como(v_jm, 'insert into public.compras_ordenes (fecha) values (null)')
       || ' / ' || pg_temp.prueba_rls_com_como(v_jm, format('select public.compras_orden_cambiar(%L, ''emitir'', ''x'')', v_e1))
       || ' ' || pg_temp.prueba_rls_com_como(v_jm, format('select public.compras_recepcion_cambiar(%L, ''publicar'')', v_r14));
  r := r || E'\n' || case when v = '0 filas / 42501 / 42501 compras_sin_permiso 42501 compras_sin_permiso' then 'OK      ' else 'FALLA   ' end || '24.1  solo miembro: lee las cinco tablas, inserta una orden y llama las dos funciones → 0 filas / 42501 / 42501 ×2 · ' || v;

  perform pg_temp.prueba_rls_com_rol(v_miembro, null);
  exception when others then
    get stacked diagnostics v_x = message_text, w = pg_exception_context;
    r := r || E'\nFALLA   ' || rpad(v_caso, 6) || 'error sin capturar; la sección 24 se corta aquí y los casos que siguen no corren · '
         || sqlstate || ' ' || v_x || ' · ' || replace(w, E'\n', ' ← ');
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('rls.res', current_setting('rls.res') || r, true);
end $$;

-- ============ Resultado (error a propósito: deshace todo) ============
do $$
declare
  r text := current_setting('rls.res');
  v_ok int := (char_length(r) - char_length(replace(r, E'\nOK ', ''))) / char_length(E'\nOK ');
  v_falla int := (char_length(r) - char_length(replace(r, E'\nFALLA', ''))) / char_length(E'\nFALLA');
  v_omitido int := (char_length(r) - char_length(replace(r, E'\nOMITIDO', ''))) / char_length(E'\nOMITIDO');
begin
  raise exception E'rls-simulacion (se deshace todo): % OK · % FALLA · % OMITIDO\n%', v_ok, v_falla, v_omitido, r;
end $$;

rollback;

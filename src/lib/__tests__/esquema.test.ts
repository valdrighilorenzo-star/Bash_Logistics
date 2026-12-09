import { readdirSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'

// Pruebas estáticas del esquema consolidado (supabase/esquema/NN-*.sql),
// leído como texto: no hace falta una base. Patrón de
// migraciones-seguridad.test.ts de team-portal.

const CARPETA = fileURLToPath(new URL('../../../supabase/esquema/', import.meta.url))
const PATRON = /^(\d{2})[a-z]?-[a-z0-9-]+\.sql$/
const NUCLEO_PR4 = ['00-base.sql', '01-seguridad.sql', '02-auditoria.sql', '03-mfa.sql', '04-instalacion-modulos.sql']
const NUCLEO_N2 = ['05-perfiles.sql', '06-avisos.sql', '07-widgets-uso.sql', '08-ia.sql', '09-storage-base.sql']

// Tablas con llave hacia productos(id) que no son líneas registradas
// (docs/modulos/inventario.md, 2.12): guardan la cantidad en unidad base y
// nacen de una línea registrada o de la publicación. La misma lista cerrada
// que no_lineas de verificar.sql
const NO_LINEAS = ['inventario_lotes', 'inventario_movimientos', 'inventario_saldos', 'inventario_costos', 'inventario_niveles']
// producto_id sin llave: la huella de la línea cuando se escribió el costo (2.6)
const HUELLAS = ['inventario_lineas_costos']

const archivos = readdirSync(CARPETA)
  .filter((n) => PATRON.test(n))
  .sort()
  .map((nombre) => {
    const texto = readFileSync(CARPETA + nombre, 'utf8').replace(/\r\n?/g, '\n')
    return { nombre, texto, sql: sinComentarios(texto) }
  })

function sinComentarios(sql: string): string {
  return sql.replace(/\/\*[\s\S]*?\*\//g, '').replace(/--[^\n]*/g, '')
}

type Funcion = { nombre: string; cabecera: string; esTrigger: boolean; definer: boolean }

// Definiciones de función de public: nombre, cabecera (de los argumentos
// hasta «as $tag$») y si es de trigger o security definer. Los argumentos
// pueden traer paréntesis (default auth.uid()).
function funciones(sql: string): Funcion[] {
  const salida: Funcion[] = []
  const re = /create\s+(?:or\s+replace\s+)?function\s+public\.(\w+)\s*\(/gi
  let m: RegExpExecArray | null
  while ((m = re.exec(sql))) {
    let i = re.lastIndex
    let nivel = 1
    while (i < sql.length && nivel > 0) {
      if (sql[i] === '(') nivel++
      else if (sql[i] === ')') nivel--
      i++
    }
    const resto = sql.slice(i)
    const fin = /\bas\s+(\$[A-Za-z_]*\$)/i.exec(resto)
    const cabecera = fin ? resto.slice(0, fin.index) : resto.slice(0, 400)
    salida.push({
      nombre: m[1],
      cabecera,
      esTrigger: /returns\s+trigger\b/i.test(cabecera),
      definer: /security\s+definer/i.test(cabecera),
    })
  }
  return salida
}

const tablas = (sql: string) =>
  [...sql.matchAll(/create\s+table\s+(?:if\s+not\s+exists\s+)?public\.(\w+)/gi)].map((m) => m[1])

const revocaA = (sql: string, nombre: string, roles: string) =>
  new RegExp(`revoke\\s+execute\\s+on\\s+function\\s+public\\.${nombre}\\s*\\([^;]*\\)\\s+from\\s+${roles}`, 'i').test(sql)

describe('esquema consolidado: archivos', () => {
  it('el núcleo 00-09 existe con su nombre', () => {
    const nombres = archivos.map((a) => a.nombre)
    for (const n of [...NUCLEO_PR4, ...NUCLEO_N2]) expect(nombres).toContain(n)
  })

  it.each(archivos.map((a) => [a.nombre, a] as const))('%s tiene bloque 0 de requisitos y verificación al final', (_n, a) => {
    const requisitos = a.texto.indexOf('-- ============ 0) Requisitos')
    const verificacion = a.texto.lastIndexOf('-- ============ Verificación')
    expect(requisitos).toBeGreaterThan(-1)
    expect(verificacion).toBeGreaterThan(requisitos)
    // El bloque 0 aborta con raise exception; la verificación también
    const bloque0 = a.texto.slice(requisitos, a.texto.indexOf('end $$;', requisitos))
    expect(bloque0).toMatch(/raise\s+exception/i)
    expect(a.texto.slice(verificacion)).toMatch(/do \$\$[\s\S]*raise\s+exception[\s\S]*end \$\$;\s*$/i)
  })

  it.each(archivos.map((a) => [a.nombre, a] as const))('%s no lleva marca, correos ni emojis de una instalación', (_n, a) => {
    expect(a.texto).not.toMatch(/luce/i)
    expect(a.texto).not.toMatch(/[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.-]+/)
    expect(a.texto).not.toMatch(/\p{Extended_Pictographic}/u)
  })

  it.each(archivos.map((a) => [a.nombre, a] as const))('%s es idempotente en tablas, triggers y políticas', (_n, a) => {
    expect(a.sql).not.toMatch(/create\s+table\s+(?!if\s+not\s+exists)/i)
    expect(a.sql).not.toMatch(/create\s+(?:unique\s+)?index\s+(?!if\s+not\s+exists)/i)
    expect(a.sql).not.toMatch(/create\s+function/i)
    for (const m of a.sql.matchAll(/create\s+trigger\s+(\w+)\s+[\s\S]*?\bon\s+([\w.]+)/gi)) {
      expect(a.sql).toMatch(new RegExp(`drop\\s+trigger\\s+if\\s+exists\\s+${m[1]}\\s+on\\s+${m[2].replace('.', '\\.')}`, 'i'))
    }
    for (const m of a.sql.matchAll(/create\s+policy\s+("[^"]+"|\w+)\s+on\s+([\w.]+)/gi)) {
      // Las de aplicar_exigir_mfa se crean solo si faltan (dentro de format)
      if (m[1] === 'exigir_mfa') continue
      const nombre = m[1].replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
      expect(a.sql).toMatch(new RegExp(`drop\\s+policy\\s+if\\s+exists\\s+${nombre}\\s+on\\s+${m[2].replace('.', '\\.')}`, 'i'))
    }
  })
})

describe('esquema consolidado: tablas', () => {
  it.each(archivos.map((a) => [a.nombre, a] as const))('%s: toda tabla con RLS, revoke all y grant explícito', (_n, a) => {
    for (const t of tablas(a.sql)) {
      expect(a.sql, t).toMatch(new RegExp(`alter\\s+table\\s+public\\.${t}\\s+enable\\s+row\\s+level\\s+security`, 'i'))
      expect(a.sql, t).toMatch(new RegExp(`revoke\\s+all\\s+on\\s+table\\s+(?:[\\w.]+,\\s*)*public\\.${t}\\b[^;]*\\bfrom\\s+anon,\\s*authenticated`, 'i'))
      expect(a.sql, t).toMatch(new RegExp(`grant\\s+[^;]+\\s+on\\s+table\\s+(?:[\\w.]+,\\s*)*public\\.${t}\\b[^;]*\\bto\\s`, 'i'))
    }
  })

  it('00: quita EXECUTE a la función de plataforma rls_auto_enable() solo si es de event trigger, antes de verificar', () => {
    const base = archivos.find((a) => a.nombre === '00-base.sql')!.sql
    const revoca = base.indexOf('revoke execute on function public.rls_auto_enable() from public, anon, authenticated')
    expect(revoca).toBeGreaterThan(-1)
    expect(base).toMatch(/prorettype = 'pg_catalog\.event_trigger'::regtype/)
    expect(revoca).toBeLessThan(base.indexOf('funciones security definer ejecutables por anon'))
  })

  it('roles trae funcion con su lista cerrada y un rol por función', () => {
    const base = archivos.find((a) => a.nombre === '00-base.sql')!.sql
    expect(base).toMatch(/funcion\s+text\s+constraint\s+roles_funcion_check\s+check\s*\(funcion is null or funcion in \('aviso_leads', 'aviso_perdidas', 'qa'\)\)/i)
    expect(base).toMatch(/create\s+unique\s+index\s+if\s+not\s+exists\s+roles_funcion_unica\s+on\s+public\.roles\s*\(funcion\)\s+where\s+funcion\s+is\s+not\s+null/i)
  })

  it('profiles trae es_servicio y el freno solo deja cambiarlo sin sesión (ni un administrador: saltaría nucleo.miembros)', () => {
    const base = archivos.find((a) => a.nombre === '00-base.sql')!.sql
    expect(base).toMatch(/es_servicio\s+boolean\s+not\s+null\s+default\s+false/i)
    expect(base).toMatch(/new\.es_servicio is distinct from old\.es_servicio\s+and auth\.uid\(\) is not null then\s+new\.es_servicio := old\.es_servicio;/i)
  })

  it('las semillas son solo los roles de sistema admin y member', () => {
    const inserts = archivos.flatMap((a) => [...a.sql.matchAll(/insert\s+into\s+public\.(\w+)/gi)].map((m) => `${a.nombre}:${m[1]}`))
    // 02 y 01 insertan desde funciones (audit_log, api_rate_limits) y la fila única de interruptores
    expect(inserts.filter((i) => i.endsWith(':roles'))).toEqual(['00-base.sql:roles'])
    const base = archivos.find((a) => a.nombre === '00-base.sql')!.sql
    const semilla = /insert\s+into\s+public\.roles[^;]*;/i.exec(base)![0]
    expect([...semilla.matchAll(/\('(\w+)',/g)].map((m) => m[1])).toEqual(['admin', 'member'])
  })

  it('audit_log es inmutable: sin políticas ni grants de update o delete', () => {
    const aud = archivos.find((a) => a.nombre === '02-auditoria.sql')!.sql
    expect(aud).not.toMatch(/create\s+policy[^;]+on\s+public\.audit_log\s+for\s+(?:update|delete|all)/i)
    expect(aud).toMatch(/revoke\s+all\s+on\s+table\s+public\.audit_log\s+from\s+anon,\s*authenticated,\s*service_role/i)
    expect(aud).not.toMatch(/grant\s+[^;]*(?:update|delete|all)[^;]*on\s+table\s+public\.audit_log/i)
  })
})

describe('esquema consolidado: funciones', () => {
  const todas = archivos.flatMap((a) => funciones(a.sql).map((f) => ({ ...f, archivo: a.nombre, sql: a.sql })))

  it('encuentra las funciones del núcleo', () => {
    const nombres = todas.map((f) => f.nombre)
    for (const n of ['is_admin', 'has_perm', 'get_my_role', 'shares_role', 'permisos_solo_admin', 'roles_guard_escalada',
                     'rate_limit_hit', 'cuentas_servicio_ids', 'auditar_cambio', 'seguridad_resumen', 'mfa_ok', 'aplicar_exigir_mfa']) {
      expect(nombres).toContain(n)
    }
  })

  it.each(todas.map((f) => [`${f.archivo} ${f.nombre}`, f] as const))('%s fija search_path', (_n, f) => {
    expect(f.cabecera).toMatch(/set\s+search_path\s*=\s*public,\s*pg_temp/i)
  })

  it.each(todas.filter((f) => f.definer).map((f) => [`${f.archivo} ${f.nombre}`, f] as const))('%s (security definer) revoca EXECUTE a public y anon', (_n, f) => {
    expect(revocaA(f.sql, f.nombre, 'public,\\s*anon')).toBe(true)
  })

  it.each(todas.filter((f) => f.esTrigger).map((f) => [`${f.archivo} ${f.nombre}`, f] as const))('%s (trigger) queda cerrada a public, anon y authenticated', (_n, f) => {
    expect(revocaA(f.sql, f.nombre, 'public,\\s*anon,\\s*authenticated')).toBe(true)
  })

  // Regla de la 87: desde los privilegios por defecto nada se hereda; cada
  // función no trigger declara quién la ejecuta o queda cerrada a todos
  it.each(todas.filter((f) => !f.esTrigger).map((f) => [`${f.archivo} ${f.nombre}`, f] as const))('%s tiene grant execute explícito o queda solo para el dueño', (_n, f) => {
    const grant = new RegExp(`grant\\s+execute\\s+on\\s+function\\s+public\\.${f.nombre}\\s*\\([^;]*\\)\\s+to\\s`, 'i').test(f.sql)
    expect(grant || revocaA(f.sql, f.nombre, 'public,\\s*anon,\\s*authenticated')).toBe(true)
  })

  it('seguridad_resumen() y rate_limit_hit() son solo de la service role', () => {
    const sql = archivos.map((a) => a.sql).join('\n')
    expect(sql).toMatch(/grant\s+execute\s+on\s+function\s+public\.seguridad_resumen\(\)\s+to\s+service_role;/i)
    expect(sql).toMatch(/grant\s+execute\s+on\s+function\s+public\.rate_limit_hit\(text, int, int\)\s+to\s+service_role;/i)
  })

  it('los privilegios por defecto de la 87 van antes que cualquier función de 01 en adelante', () => {
    const seg = archivos.find((a) => a.nombre === '01-seguridad.sql')!.sql
    const defecto = seg.search(/alter\s+default\s+privileges\s+for\s+role\s+postgres\s+revoke\s+execute\s+on\s+functions\s+from\s+public/i)
    expect(defecto).toBeGreaterThan(-1)
    expect(defecto).toBeLessThan(seg.search(/create\s+or\s+replace\s+function/i))
    expect(seg).toMatch(/in\s+schema\s+public\s+revoke\s+execute\s+on\s+functions\s+from\s+anon/i)
    expect(seg).toMatch(/in\s+schema\s+public\s+revoke\s+all\s+on\s+tables\s+from\s+anon/i)
  })

  it('roles_guard_escalada protege los roles de sistema y los que tienen funcion, sin lista de nombres', () => {
    const f = /function\s+public\.roles_guard_escalada\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(archivos.map((a) => a.sql).join('\n'))![1]
    expect(f).toMatch(/old\.is_system or old\.funcion is not null/i)
    expect(f).toMatch(/new\.funcion is distinct from old\.funcion/i)
    expect(f).not.toMatch(/v_reservados/i)
  })

  it('aplicar_exigir_mfa() crea la política restrictiva en public y en storage.objects y solo la ejecuta el dueño', () => {
    const mfa = archivos.find((a) => a.nombre === '03-mfa.sql')!.sql
    const cuerpo = /function\s+public\.aplicar_exigir_mfa\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(mfa)![1]
    expect(cuerpo).toMatch(/create policy exigir_mfa on public\.%I as restrictive for all to authenticated using \(\(select public\.mfa_ok\(\)\)\)/)
    expect(cuerpo).toMatch(/create policy exigir_mfa on storage\.objects as restrictive for all to authenticated/)
    expect(cuerpo).toMatch(/not exists/i)
    expect(mfa).not.toMatch(/function\s+public\.aplicar_exigir_mfa\(\)[^$]*security\s+definer/i)
    expect(mfa).toMatch(/revoke\s+execute\s+on\s+function\s+public\.aplicar_exigir_mfa\(\)\s+from\s+public,\s*anon,\s*authenticated,\s*service_role/i)
    expect(mfa).toMatch(/select\s+public\.aplicar_exigir_mfa\(\);/i)
    // Una exigir_mfa permisiva no exige nada y abre la tabla: solo cuenta la restrictiva y la otra se reemplaza
    expect(cuerpo.match(/p\.policyname = 'exigir_mfa' and p\.permissive = 'RESTRICTIVE'/g)?.length).toBe(2)
    expect(cuerpo).toMatch(/drop policy if exists exigir_mfa on public\.%I/)
    expect(cuerpo).toMatch(/drop policy if exists exigir_mfa on storage\.objects/)
  })
})

describe('esquema consolidado: 04-instalacion-modulos', () => {
  const sql = archivos.find((a) => a.nombre === '04-instalacion-modulos.sql')!.sql
  const texto04 = archivos.find((a) => a.nombre === '04-instalacion-modulos.sql')!.texto
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]

  it('modulos_instalacion no tiene políticas ni grants de escritura para la API', () => {
    const politicas = [...sql.matchAll(/create\s+policy\s+\S+\s+on\s+public\.modulos_instalacion\s+([^;]*);/gi)].map((m) => m[1])
    expect(politicas.length).toBe(1)
    expect(politicas[0]).toMatch(/^for\s+select\s+to\s+authenticated/i)
    expect(sql).toMatch(/revoke\s+all\s+on\s+table\s+public\.modulos_instalacion\s+from\s+anon,\s*authenticated;/i)
    const grants = [...sql.matchAll(/grant\s+([^;]+?)\s+on\s+table\s+public\.modulos_instalacion\s+to\s+(\w+)/gi)].map((m) => [m[1].toLowerCase(), m[2]])
    expect(grants).toEqual([['select', 'authenticated'], ['all', 'service_role']])
    expect(sql).toMatch(/check\s*\(slug <> 'nucleo' or activo\)/i)
  })

  it('instalacion: fila única, lectura para todos y update solo de un administrador, sin insert ni delete', () => {
    expect(sql).toMatch(/id int primary key default 1 check \(id = 1\)/i)
    expect(sql).toMatch(/grant\s+select,\s*update\s+on\s+table\s+public\.instalacion\s+to\s+authenticated/i)
    expect(sql).not.toMatch(/grant\s+[^;]*(?:insert|delete|all)[^;]*on\s+table\s+public\.instalacion/i)
    expect(sql).toMatch(/policy\s+instalacion_update\s+on\s+public\.instalacion\s+for\s+update\s+to\s+authenticated\s+using\s+\(\(select public\.is_admin\(\)\)\)\s+with\s+check\s+\(\(select public\.is_admin\(\)\)\)/i)
    expect(sql).toMatch(/check\s*\(public\.tema_valido\(tema\)\)/i)
  })

  it.each(['has_modulo', 'puede_ver_app', 'limite_modulo', 'modulos_consumo'])('%s es security definer con search_path, revoke a public y anon y grant a authenticated', (nombre) => {
    const f = funciones(sql).find((x) => x.nombre === nombre)!
    expect(f.definer).toBe(true)
    expect(f.cabecera).toMatch(/set\s+search_path\s*=\s*public,\s*pg_temp/i)
    expect(revocaA(sql, nombre, 'public,\\s*anon')).toBe(true)
    expect(sql).toMatch(new RegExp(`grant\\s+execute\\s+on\\s+function\\s+public\\.${nombre}\\s*\\([^;]*\\)\\s+to\\s+authenticated`, 'i'))
  })

  it('has_modulo da true al núcleo y puede_ver_app v2 exige el módulo activo antes que el permiso', () => {
    expect(cuerpo('has_modulo')).toMatch(/p_slug = 'nucleo'\s+or exists \(select 1 from public\.modulos_instalacion m where m\.slug = p_slug and m\.activo\)/i)
    expect(cuerpo('puede_ver_app')).toMatch(/p_slug = 'nucleo'\s+or \(public\.has_modulo\(p_slug\)\s+and \(public\.is_admin\(\) or public\.has_perm\('app_' \|\| p_slug\) or p_slug = any \(array\[[^\]]*\]\)\)\)/i)
    expect(sql).not.toMatch(/portal_apps/i)
  })

  it('puede_ver_app deja pasar los mismos módulos sin app_<slug> que puedeVerModulo', async () => {
    const { MODULOS } = await import('../modulos')
    const sinApp = MODULOS.filter((m) => m.slug !== 'nucleo' && m.estado === 'disponible' && !m.permisos.some((p) => p.clave === `app_${m.slug}`))
      .map((m) => m.slug)
      .sort()
    const lista = /p_slug = any \(array\[([^\]]*)\]\)/.exec(cuerpo('puede_ver_app'))![1]
    expect([...lista.matchAll(/'([^']+)'/g)].map((m) => m[1]).sort()).toEqual(sinApp)
  })

  it('limite_modulo acota el número al rango de bigint antes del cast', () => {
    expect(cuerpo('limite_modulo')).toMatch(/greatest\(least\(floor\(\(m\.limites ->> p_clave\)::numeric\), 9223372036854775807\), 0\)::bigint/)
  })

  it('instalacion.zona_horaria solo admite zonas de pg_timezone_names', () => {
    expect(sql).toMatch(/zona_horaria text not null default 'America\/Bogota'\s+constraint instalacion_zona_check check \(public\.zona_horaria_valida\(zona_horaria\)\)/i)
    expect(cuerpo('zona_horaria_valida')).toMatch(/from pg_catalog\.pg_timezone_names z where z\.name = p_zona/)
    expect(sql).toMatch(/grant\s+execute\s+on\s+function\s+public\.zona_horaria_valida\(text\)\s+to\s+authenticated,\s*service_role/i)
  })

  it('modulos_consumo es solo para un administrador o la service role', () => {
    expect(cuerpo('modulos_consumo')).toMatch(/if not \(public\.is_admin\(\) or coalesce\(auth\.jwt\(\) ->> 'role', ''\) = 'service_role'\) then\s+raise exception[^;]*errcode = '42501'/i)
  })

  it('aplicar_politica_modulo crea una política restrictiva con has_modulo en un initPlan y solo la ejecuta el dueño', () => {
    const c = cuerpo('aplicar_politica_modulo')
    expect(c).toMatch(/create policy %I on %s as restrictive for all to authenticated using \(\(select public\.has_modulo\(%L\)\)\) with check \(\(select public\.has_modulo\(%L\)\)\)/)
    expect(c).toMatch(/'modulo_' \|\| v_slug/)
    expect(c).toMatch(/v_slug = 'nucleo'/)
    expect(funciones(sql).find((f) => f.nombre === 'aplicar_politica_modulo')!.definer).toBe(false)
    expect(sql).toMatch(/revoke\s+execute\s+on\s+function\s+public\.aplicar_politica_modulo\(regclass, text\[\]\)\s+from\s+public,\s*anon,\s*authenticated,\s*service_role/i)
  })

  it('tema_valido admite solo las primitivas de public/tema.js con valores #rrggbb en minúscula', () => {
    const temaJs = readFileSync(fileURLToPath(new URL('../../../public/tema.js', import.meta.url)), 'utf8')
    const deTemaJs = [...(/var PRIMITIVAS = \[([\s\S]*?)\];/.exec(temaJs)![1].matchAll(/'([^']+)'/g))].map((m) => m[1])
    // Con el texto entero: el lector sin comentarios corta en el «--» de cada clave
    const c = /function\s+public\.tema_valido\(p_tema jsonb\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(texto04)![1]
    const deSql = [...(/array\[([\s\S]*?)\]::text\[\]/.exec(c)![1].matchAll(/'([^']+)'/g))].map((m) => m[1])
    expect(deSql.length).toBeGreaterThan(20)
    expect(deSql.sort()).toEqual(deTemaJs.sort())
    expect(c).toMatch(/jsonb_typeof\(e\.value\) <> 'string'/)
    expect(c).toContain("!~ '^#[0-9a-f]{6}$'")
    expect(/function\s+public\.tema_valido\(p_tema jsonb\)\s+returns boolean language sql immutable/i.test(sql)).toBe(true)
  })

  it('el trigger de miembros no cuenta las cuentas de servicio y la semilla trae nucleo con miembros = 10 (PP-LIM)', () => {
    const c = cuerpo('profiles_limite_miembros')
    expect(c).toMatch(/public\.limite_modulo\('nucleo', 'miembros'\)/)
    // es_servicio de app_metadata se marca antes de mirar el límite (también sin límite)
    expect(c).toMatch(/raw_app_meta_data ->> 'es_servicio', ''\) = 'true'\) then\s+update public\.profiles set es_servicio = true where id = new\.id;/)
    expect(c.indexOf("raw_app_meta_data ->> 'es_servicio'")).toBeLessThan(c.indexOf("limite_modulo('nucleo', 'miembros')"))
    expect(c).toMatch(/where not p\.es_servicio/)
    // Al confirmar, el perfil nuevo ya está contado
    expect(c).toMatch(/if v_n > v_limite then\s+raise exception 'limite_miembros/)
    // Diferido: la API Admin de Auth escribe app_metadata después del INSERT, en la misma transacción
    expect(sql).toMatch(/create\s+constraint\s+trigger\s+profiles_limite_miembros\s+after\s+insert\s+on\s+public\.profiles\s+deferrable\s+initially\s+deferred/i)
    expect(sql).toMatch(/tgdeferrable and tginitdeferred/)
    expect(sql).toMatch(/values \('nucleo', true, '\{"miembros": 10\}'\)\s+on conflict \(slug\) do nothing/i)
  })
})

describe('esquema consolidado: 05 a 09', () => {
  const de = (nombre: string) => archivos.find((a) => a.nombre === nombre)!.sql
  const cuerpoEn = (sql: string, nombre: string) =>
    new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  // Políticas de storage.objects: nombre, comando, roles y expresiones
  const politicasStorage = [...de('09-storage-base.sql').matchAll(/create\s+policy\s+("[^"]+"|\w+)\s+on\s+storage\.objects\s+([^;]*);/gi)]
    .map((m) => ({ nombre: m[1], resto: m[2].replace(/\s+/g, ' ') }))

  it.each(NUCLEO_N2)('%s llama a aplicar_exigir_mfa() antes de verificar', (nombre) => {
    const sql = de(nombre)
    const llamada = sql.search(/select\s+public\.aplicar_exigir_mfa\(\);/i)
    expect(llamada).toBeGreaterThan(-1)
    expect(llamada).toBeLessThan(sql.lastIndexOf('do $$'))
  })

  it('05: columnas de la 90 con sus CHECK y el freno laboral solo deja pasar a admin o manage_members', () => {
    const sql = de('05-perfiles.sql')
    for (const c of ['area', 'extension', 'responsable_id', 'fecha_ingreso', 'bio', 'enlaces']) {
      expect(sql).toMatch(new RegExp(`alter\\s+table\\s+public\\.profiles\\s+add\\s+column\\s+if\\s+not\\s+exists\\s+${c}\\b`, 'i'))
    }
    expect(sql).toMatch(/check \(public\.enlaces_validos\(enlaces\)\)/)
    expect(cuerpoEn(sql, 'enlaces_validos')).toContain("e.url !~ '^https://[^[:space:]]{1,200}$'")
    expect(/function\s+public\.enlaces_validos\(p_enlaces text\[\]\)\s+returns boolean language sql immutable/i.test(sql)).toBe(true)
    const guard = cuerpoEn(sql, 'guard_profile_laboral')
    expect(guard).toMatch(/if not public\.is_admin\(\) and not public\.has_perm\('manage_members'\) then\s+new\.area := old\.area;\s+new\.responsable_id := old\.responsable_id;\s+new\.fecha_ingreso := old\.fecha_ingreso;/)
    expect(guard).not.toMatch(/new\.bio := old\.bio|new\.enlaces := old\.enlaces/)
  })

  it('05: la política de la 88 sigue en 00-base con is_admin(id) y 05 la comprueba sin redefinirla', () => {
    const base = de('00-base.sql')
    expect(base).toMatch(/policy "gestores actualizan perfiles"[\s\S]*?using \(\(select public\.is_admin\(\)\) or \(\(select public\.has_perm\('manage_members'\)\) and not public\.is_admin\(id\)\)\)\s+with check \(\(select public\.is_admin\(\)\) or \(\(select public\.has_perm\('manage_members'\)\) and not public\.is_admin\(id\)\)\);/)
    const perfiles = de('05-perfiles.sql')
    expect(perfiles).not.toMatch(/create\s+policy/i)
    expect(perfiles).toMatch(/p\.policyname = 'gestores actualizan perfiles'[\s\S]*?p\.qual like '%is_admin\(id\)%' and p\.with_check like '%is_admin\(id\)%'/)
  })

  it('06: user_notifications sin insert para la API, update solo de read y enlace interno', () => {
    const sql = de('06-avisos.sql')
    expect(sql).not.toMatch(/create\s+policy\s+\S+\s+on\s+public\.user_notifications\s+for\s+(?:insert|all)/i)
    expect(sql).toMatch(/grant select, delete on table public\.user_notifications to authenticated;/)
    expect(sql).toMatch(/grant update \(read\) on table public\.user_notifications to authenticated;/)
    expect(sql).not.toMatch(/grant\s+[^;]*insert[^;]*on\s+table\s+public\.user_notifications\s+to\s+authenticated/i)
    expect(sql).toMatch(/constraint user_notifications_link_interno check \(link = '\/' or link ~ '\^\/\[A-Za-z\]'\)/)
    for (const cmd of ['select', 'update', 'delete']) {
      expect(sql).toMatch(new RegExp(`policy\\s+user_notifications_${cmd}\\s+on\\s+public\\.user_notifications\\s+for\\s+${cmd}\\s+to\\s+authenticated\\s+using\\s+\\(user_id = \\(select auth\\.uid\\(\\)\\)`, 'i'))
    }
  })

  it('06: push_notification no avisa al actor y solo la ejecutan el dueño y los triggers', () => {
    const sql = de('06-avisos.sql')
    expect(cuerpoEn(sql, 'push_notification')).toMatch(/if p_actor is not null and p_user = p_actor then return; end if;/)
    expect(sql).toMatch(/revoke execute on function public\.push_notification\(uuid, uuid, text, text, text, text\) from public, anon, authenticated;/)
    expect(sql).not.toMatch(/grant\s+execute\s+on\s+function\s+public\.push_notification/i)
  })

  it('06: cada quien gestiona solo sus suscripciones push', () => {
    const sql = de('06-avisos.sql')
    const politicas = [...sql.matchAll(/create\s+policy\s+(\w+)\s+on\s+public\.push_subscriptions\s+([^;]*);/gi)]
    expect(politicas.map((m) => m[1]).sort()).toEqual(['push_subscriptions_delete', 'push_subscriptions_insert', 'push_subscriptions_select', 'push_subscriptions_update'])
    for (const m of politicas) expect(m[2]).toMatch(/user_id = \(select auth\.uid\(\)\)/)
  })

  it('07: portal_uso solo lo escribe uso_latido, con topes, y solo lo lee un administrador', () => {
    const sql = de('07-widgets-uso.sql')
    const grants = [...sql.matchAll(/grant\s+([^;]+?)\s+on\s+table\s+public\.portal_uso\s+to\s+(\w+)/gi)].map((m) => [m[1].toLowerCase(), m[2]])
    expect(grants).toEqual([['select', 'authenticated'], ['select, insert, update, delete', 'service_role']])
    expect(sql).toMatch(/policy\s+portal_uso_select\s+on\s+public\.portal_uso\s+for\s+select\s+to\s+authenticated\s+using\s+\(\(select public\.is_admin\(\)\)\)/i)
    const latido = cuerpoEn(sql, 'uso_latido')
    expect(latido).toContain('least(greatest(coalesce(p_minutos, 0), 0), 5)')
    expect(latido).toContain('least(greatest(coalesce(p_aperturas, 0), 0), 20)')
    expect(latido).toContain('least(u.minutos + excluded.minutos, 1440)')
    expect(latido).toMatch(/if not public\.mfa_ok\(\) then/)
    expect(latido).toContain('public.zona_instalacion()')
    expect(sql).not.toMatch(/'America\/Bogota'\)::date|at time zone 'America\/Bogota'/)
    expect(sql).toMatch(/revoke execute on function public\.uso_purgar\(int\) from public, anon, authenticated;\s+grant execute on function public\.uso_purgar\(int\) to service_role;/)
    expect(cuerpoEn(sql, 'uso_purgar')).toMatch(/greatest\(coalesce\(p_dias, [^;]*, 90\), 30\)/)
  })

  it('07: las lecturas de la pestaña Uso son security invoker', () => {
    const sql = de('07-widgets-uso.sql')
    for (const n of ['uso_resumen', 'uso_detalle_usuario', 'acciones_resumen']) {
      const f = funciones(sql).find((x) => x.nombre === n)!
      expect(f.definer, n).toBe(false)
      expect(f.cabecera, n).toMatch(/security\s+invoker/i)
    }
  })

  it('07: la semilla de widgets es la del núcleo en src/lib/modulos.ts y la gestión pide manage_apps', async () => {
    const { MODULOS, NUCLEO } = await import('../modulos')
    const sql = de('07-widgets-uso.sql')
    const semilla = /insert\s+into\s+public\.portal_widgets[^;]*;/i.exec(sql)![0]
    const ids = [...semilla.matchAll(/\('([a-z0-9-]+)',/g)].map((m) => m[1])
    expect(ids).toEqual([...MODULOS.find((m) => m.slug === NUCLEO)!.widgets])
    expect(semilla).toMatch(/on conflict \(id\) do nothing/i)
    expect(sql).toMatch(/policy\s+portal_widgets_gestion\s+on\s+public\.portal_widgets\s+for\s+all\s+to\s+authenticated\s+using\s+\(\(select public\.has_perm\('manage_apps'\)\)\)\s+with\s+check\s+\(\(select public\.has_perm\('manage_apps'\)\)\)/i)
  })

  it('08: ai_usage sin escritura para la API y solo la lee un administrador', () => {
    const sql = de('08-ia.sql')
    const politicas = [...sql.matchAll(/create\s+policy\s+(\w+)\s+on\s+public\.ai_usage\s+([^;]*);/gi)]
    expect(politicas.length).toBe(1)
    expect(politicas[0][2]).toMatch(/^for\s+select\s+to\s+authenticated\s+using\s+\(\(select public\.is_admin\(\)\)\)/i)
    const grants = [...sql.matchAll(/grant\s+([^;]+?)\s+on\s+table\s+public\.ai_usage\s+to\s+(\w+)/gi)].map((m) => [m[1].toLowerCase(), m[2]])
    expect(grants).toEqual([['select', 'authenticated'], ['all', 'service_role']])
  })

  it('09: ninguna política de storage.objects va a anon ni a public, y ninguna SELECT con bucket_id a secas', () => {
    expect(politicasStorage.length).toBeGreaterThan(0)
    for (const p of politicasStorage) {
      expect(p.resto, p.nombre).toMatch(/\bto authenticated\b/)
      expect(p.resto, p.nombre).not.toMatch(/\bto (?:anon|public)\b|,\s*anon\b/)
      if (/for (?:select|all)\b/.test(p.resto)) {
        expect(p.resto, p.nombre).not.toMatch(/using \(bucket_id = '[^']+'\)/)
        expect(p.resto, p.nombre).toMatch(/using \(bucket_id = '[^']+' and /)
      }
    }
    expect(politicasStorage.some((p) => /bucket_id = 'marca'/.test(p.resto) && /for (?:select|all|update|delete)\b/.test(p.resto))).toBe(false)
  })

  it('09: los avatares solo en la carpeta propia y marca solo para un administrador', () => {
    const avatares = politicasStorage.filter((p) => /bucket_id = 'avatares'/.test(p.resto))
    expect(avatares.map((p) => /for (\w+)/.exec(p.resto)![1]).sort()).toEqual(['delete', 'insert', 'select', 'update'])
    for (const p of avatares) {
      const clausulas = p.resto.match(/\(bucket_id = 'avatares'[^;]*?::text\)/g) ?? []
      expect(clausulas.length, p.nombre).toBe(/for update/.test(p.resto) ? 2 : 1)
      for (const c of clausulas) expect(c).toContain("(storage.foldername(name))[1] = (select auth.uid())::text")
    }
    const marca = politicasStorage.filter((p) => /bucket_id = 'marca'/.test(p.resto))
    expect(marca.length).toBe(1)
    expect(marca[0].resto).toMatch(/^for insert to authenticated with check \(bucket_id = 'marca' and \(select public\.is_admin\(\)\)\)$/)
  })

  it('09: el tope de almacenamiento es una política restrictiva de INSERT con almacenamiento_disponible() (PP-ALM)', () => {
    const sql = de('09-storage-base.sql')
    const tope = politicasStorage.find((p) => p.nombre === 'tope_almacenamiento')!
    expect(tope.resto).toBe('as restrictive for insert to authenticated with check ((select public.almacenamiento_disponible()))')
    const f = funciones(sql).find((x) => x.nombre === 'almacenamiento_disponible')!
    expect(f.definer).toBe(true)
    expect(f.cabecera).toMatch(/stable/i)
    const c = cuerpoEn(sql, 'almacenamiento_disponible')
    expect(c).toMatch(/when public\.limite_modulo\('nucleo', 'almacenamiento_mb'\) is null then true/)
    expect(c).toMatch(/from storage\.objects o/)
    expect(c).toContain("< public.limite_modulo('nucleo', 'almacenamiento_mb')::numeric * 1048576")
    expect(sql).toMatch(/grant execute on function public\.almacenamiento_disponible\(\) to authenticated;/)
  })

  it('09: los buckets son públicos y avatares no admite SVG', () => {
    const insert = /insert\s+into\s+storage\.buckets[^;]*;/i.exec(de('09-storage-base.sql'))![0]
    expect(insert).toMatch(/\('marca', 'marca', true,/)
    expect(insert).toMatch(/\('avatares', 'avatares', true, \d+, array\[[^\]]*\]\)/)
    expect(/\('avatares'[^)]*\]\)/.exec(insert)![0]).not.toContain('svg')
    // Las fuentes de la sección Tema se sirven desde marca
    expect(/\('marca'[^)]*\]\)/.exec(insert)![0]).toMatch(/'font\/woff2', 'font\/woff'/)
  })

  it('el shell sube los avatares al bucket avatares, en la carpeta del miembro', () => {
    const data = readFileSync(fileURLToPath(new URL('../data.ts', import.meta.url)), 'utf8')
    expect(data).toMatch(/export function uploadAvatar\(file: File, userId: string\): Promise<string> \{\s+return uploadSiteImage\(file, userId, 'avatares'\)/)
  })
})

describe('supabase/pruebas/rls-simulacion.sql', () => {
  const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
  const bloques = sim.split(/\n(?=-- ============ )/)

  it('va en BEGIN … ROLLBACK y termina con el resultado como error', () => {
    const codigo = sinComentarios(sim).trim()
    expect(codigo.startsWith('begin;')).toBe(true)
    expect(codigo.endsWith('rollback;')).toBe(true)
    expect(sim).toMatch(/raise exception E'rls-simulacion \(se deshace todo\)/)
    expect(sinComentarios(sim)).not.toMatch(/\bcommit\b/i)
  })

  // Un $ suelto no es una comilla de dólar: Postgres rechaza el archivo
  // entero y no corre ninguna sección
  it('cada bloque abre con do $$ y cierra con end $$;', () => {
    expect(sim).not.toMatch(/^do \$(?!\$)/m)
    expect(sim).not.toMatch(/^end \$(?!\$)/m)
    expect(sim.match(/^do \$\$$/gm)?.length).toBe(sim.match(/^end \$\$;$/gm)?.length)
  })

  it('tiene las secciones 0 a 24 y la 0 lee instalador.cuentas_prueba', () => {
    for (let n = 0; n <= 24; n++) expect(sim).toContain(`-- ============ ${n}) `)
    expect(bloques.find((b) => b.startsWith('-- ============ 0) '))).toMatch(/from instalador\.cuentas_prueba where rol = 'qa'/)
  })

  it('cada sección después de la 0 se niega a correr suelta', () => {
    const secciones = bloques.filter((b) => /^-- ============ [1-9]\d*\) /.test(b))
    expect(secciones.length).toBe(24)
    for (const s of secciones) expect(s).toMatch(/current_setting\('rls\.txid', true\) is distinct from txid_current\(\)::text then\s+raise exception/)
  })

  it('la sección 1 borra los claims del miembro antes de crear los roles de prueba como postgres', () => {
    const s1 = bloques.find((b) => b.startsWith('-- ============ 1) '))!
    const alta = s1.indexOf("insert into public.roles (name, permissions, position) values ('prueba-rls-gestor'")
    const ultimoReset = s1.lastIndexOf('reset role;', alta)
    expect(alta).toBeGreaterThan(-1)
    expect(s1.slice(ultimoReset, alta)).toContain("perform set_config('request.jwt.claims', '', true);")
  })

  it('la sección 7 dispara el trigger diferido en cada caso y sigue el orden de la API Admin de Auth', () => {
    const s7 = bloques.find((b) => b.startsWith('-- ============ 7) '))!
    expect(s7.match(/set constraints public\.profiles_limite_miembros immediate;/g)?.length).toBe(5)
    expect(s7.match(/set constraints public\.profiles_limite_miembros deferred;/g)?.length).toBe(5)
    expect(s7).toMatch(/update auth\.users set raw_app_meta_data = raw_app_meta_data \|\| '\{"es_servicio": true\}'/)
  })

  it('las secciones 8 a 11 salen OMITIDO si falta su archivo de 05 a 09', () => {
    const omite: [number, string][] = [[8, '05-perfiles.sql'], [9, '06-avisos.sql'], [10, '08-ia.sql'], [11, '09-storage-base.sql']]
    for (const [n, archivo] of omite) {
      const s = bloques.find((b) => b.startsWith(`-- ============ ${n}) `))!
      expect(s, String(n)).toContain(`OMITIDO ${n}`)
      expect(s, String(n)).toContain(archivo)
    }
  })

  it('la 14 sale OMITIDO sin 01b y prueba el último admin sin sesión, también la baja en Auth', () => {
    const s14 = bloques.find((b) => b.startsWith('-- ============ 14) '))!
    expect(s14).toContain('OMITIDO 14    último administrador · falta 01b-ultimo-administrador.sql')
    for (const caso of ['14.1', '14.3', '14.4', '14.5', '14.6', '14.7', '14.8']) expect(s14, caso).toContain(`'${caso}  `)
    expect(s14).toContain('delete from auth.users where id = v_admin;')
    expect(s14).toContain('truncate public.user_roles;')
    // 14.1 con sesión y aal2; los casos del último, sin claims
    expect(s14).toMatch(/json_build_object\('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2'\)/)
    const ultimo = s14.slice(s14.indexOf('-- 14.3'), s14.indexOf('-- 14.7'))
    expect(ultimo).not.toContain('request.jwt.claims')
  })

  it('la 15 sale OMITIDO sin 21c, omite el negativo si la cuenta ya exporta y cuenta la fila de auditoría', () => {
    const s15 = bloques.find((b) => b.startsWith('-- ============ 15) '))!
    expect(s15).toContain('OMITIDO 15    exportar crm · falta 21c-crm-exportar.sql')
    expect(s15).toMatch(/if public\.has_perm\('exportar_crm'\) then\s+r := r \|\| E'\\nOMITIDO 15\.1/)
    expect(s15).toMatch(/action = 'crm\.exportar'/)
    expect(s15).toMatch(/pg_get_function_result\(p\.oid\) ~\* 'salud'/)
    expect(s15).toMatch(/or p\.proretset or p\.prorettype <> 'jsonb'::regtype/)
    for (const caso of ['15.1', '15.2', '15.3', '15.4', '15.5']) expect(s15, caso).toContain(`'${caso}  `)
    expect(s15).toContain('generate_series(1, 10001)')
    expect(s15).toMatch(/when v = 'crm_exportar_tope' and v_m = 0 then 'OK/)
  })

  it('la sección 11 prueba el tope con almacenamiento_mb = 0 y vuelve a null', () => {
    const s11 = bloques.find((b) => b.startsWith('-- ============ 11) '))!
    expect(s11).toContain(`'{"almacenamiento_mb": 0}'`)
    expect(s11.indexOf(`'{"almacenamiento_mb": 0}'`)).toBeLessThan(s11.lastIndexOf(`'{"almacenamiento_mb": null}'`))
  })

  it('no lleva marca, correos ni emojis de una instalación', () => {
    expect(sim).not.toMatch(/luce/i)
    expect(sim).not.toMatch(/[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.-]+/)
    expect(sim).not.toMatch(/\p{Extended_Pictographic}/u)
  })
})

describe('esquema: 21-crm', () => {
  const a = archivos.find((x) => x.nombre === '21-crm.sql')!
  const sql = a.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]

  it('cada tabla del registro crm lleva aplicar_politica_modulo y se crea en el archivo', async () => {
    const { tablasDe } = await import('../modulos')
    const lista = tablasDe('crm')
    expect(lista.length).toBe(9)
    for (const t of lista) {
      expect(tablas(sql), t).toContain(t)
      expect(sql, t).toMatch(new RegExp(`select\\s+public\\.aplicar_politica_modulo\\('public\\.${t}',\\s*array\\['crm'\\]\\);`, 'i'))
    }
    expect(sql.search(/select\s+public\.aplicar_exigir_mfa\(\);/i)).toBeLessThan(sql.lastIndexOf('do $$'))
  })

  it('ninguna política abre con true', () => {
    expect(sql).not.toMatch(/using\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/with\s+check\s*\(\s*true\s*\)/i)
  })

  it('las políticas de delete exigen is_admin', () => {
    const del = [...sql.matchAll(/create\s+policy\s+\w+\s+on\s+public\.(crm_\w+)\s+for\s+delete\s+([^;]*);/gi)]
    expect(del.length).toBeGreaterThan(3)
    for (const m of del) expect(m[2], m[1]).toMatch(/\(select public\.is_admin\(\)\)/)
  })

  it('crm_salud no tiene grant ni política para authenticated', () => {
    for (const m of sql.matchAll(/grant\s+([^;]+?)\s+on\s+table\s+([^;]+?)\s+to\s+([^;]+);/gi)) {
      if (/public\.crm_salud\b/.test(m[2])) expect(m[3]).not.toMatch(/authenticated|anon/)
    }
    expect(sql).not.toMatch(/create\s+policy\s+\w+\s+on\s+public\.crm_salud\b/i)
  })

  it.each(['crm_salud_leer', 'crm_salud_guardar', 'crm_salud_borrar'])('%s: definer, search_path, revoke, aal2 y registro del acceso', (n) => {
    const f = funciones(sql).find((x) => x.nombre === n)!
    expect(f.definer).toBe(true)
    expect(f.cabecera).toMatch(/set\s+search_path\s*=\s*public,\s*pg_temp/i)
    expect(revocaA(sql, n, 'public,\\s*anon')).toBe(true)
    expect(sql).toMatch(new RegExp(`grant\\s+execute\\s+on\\s+function\\s+public\\.${n}\\s*\\([^;]*\\)\\s+to\\s+authenticated;`, 'i'))
    const c = cuerpo(n)
    expect(c).toMatch(/coalesce\(\(select auth\.jwt\(\) ->> 'aal'\), ''\) <> 'aal2' then\s+raise exception[^;]*errcode = '42501', hint = 'salud_mfa'/)
    expect(c).toMatch(/insert into public\.crm_accesos_salud/)
    // Permiso explícito: has_perm daría true a un administrador por serlo
    expect(c).toMatch(/public\.crm_perm_explicito\('(?:ver|edit)_salud'\)/)
    expect(c).not.toMatch(/has_perm\('(?:ver|edit)_salud'\)/)
  })

  it('crm_perm_explicito no tiene el atajo de admin y guardar exige consentimiento', () => {
    expect(cuerpo('crm_perm_explicito')).not.toMatch(/'admin'/)
    expect(cuerpo('crm_salud_guardar')).toMatch(/hint = 'salud_sin_consentimiento'/)
    expect(cuerpo('crm_salud_borrar')).toMatch(/public\.is_admin\(\) and public\.crm_perm_explicito\('edit_salud'\)/)
  })

  it('crm_buscar es security invoker y no toca salud', () => {
    const f = funciones(sql).find((x) => x.nombre === 'crm_buscar')!
    expect(f.definer).toBe(false)
    expect(f.cabecera).toMatch(/security\s+invoker/i)
    const c = cuerpo('crm_buscar')
    expect(c).not.toMatch(/salud/i)
    expect(c).toContain(String.raw`replace(replace(replace(nullif(btrim(p_q), ''), '\', '\\'), '%', '\%'), '_', '\_')`)
    expect(c).toContain('least(greatest(coalesce(p_limite, 50), 1), 200)')
  })

  it('salud no entra al historial ni a la auditoría; los consentimientos sí se auditan', () => {
    expect(sql).not.toMatch(/create\s+trigger\s+\w+[^;]*on\s+public\.crm_(?:salud|accesos_salud)\b[^;]*(?:auditar_cambio|crm_registrar_cambio)/i)
    expect(sql).not.toMatch(/create\s+trigger\s+\w+[^;]*on\s+public\.crm_consentimientos\b[^;]*crm_registrar_cambio/i)
    expect(sql).toMatch(/create\s+trigger\s+auditar_cambio\s+after\s+insert\s+or\s+update\s+on\s+public\.crm_consentimientos\b/i)
    expect(cuerpo('crm_registrar_cambio')).not.toMatch(/salud/i)
  })

  it('la verificación no pasa delete a has_any_column_privilege', () => {
    for (const m of sql.matchAll(/foreach\s+t\s+in\s+array\s+array\[([^\]]*)\]\s+loop([\s\S]*?)end\s+loop;/gi)) {
      if (/has_any_column_privilege/.test(m[2])) expect(m[1]).not.toMatch(/'delete'|'truncate'|'trigger'/)
    }
    for (const m of sql.matchAll(/has_any_column_privilege\([^)]*\)/gi)) expect(m[0]).not.toMatch(/'delete'|'truncate'|'trigger'/)
  })

  it('salud y consentimientos: on delete restrict y error claro al borrar la cuenta', () => {
    for (const t of ['crm_salud', 'crm_consentimientos']) {
      const def = new RegExp(`create\\s+table\\s+if\\s+not\\s+exists\\s+public\\.${t}\\s*\\(([\\s\\S]*?)\\n\\);`, 'i').exec(sql)![1]
      expect(def, t).toMatch(/references public\.crm_cuentas \(id\) on delete restrict/)
      expect(def, t).not.toMatch(/on delete cascade/)
      expect(sql, t).toMatch(new RegExp(`alter table public\\.${t} add constraint ${t}_cuenta_id_fkey\\s+foreign key \\(cuenta_id\\) references public\\.crm_cuentas \\(id\\) on delete restrict;`))
    }
    const c = cuerpo('crm_cuenta_borrable')
    expect(c).toMatch(/hint = 'crm_cuenta_con_salud'/)
    expect(c).toMatch(/hint = 'crm_cuenta_con_consentimientos'/)
    expect(sql).toMatch(/create trigger crm_cuenta_borrable before delete on public\.crm_cuentas/)
  })

  it('Vault: create_secret por nombre, sin firma exacta', () => {
    expect(sql).not.toMatch(/to_regprocedure\('vault\.create_secret/i)
    expect(sql).toMatch(/n\.nspname = 'vault' and p\.proname = 'create_secret'/)
  })

  it('sin clave y con filas en crm_salud aborta en vez de crear otra clave', () => {
    const bloque = /do \$\$\s*begin\s*if not exists \(select 1 from vault\.secrets where name = 'crm_salud_clave'\) then([\s\S]*?)end \$\$;/.exec(sql)![1]
    const aborta = bloque.search(/if exists \(select 1 from public\.crm_salud\) then\s+raise exception/)
    expect(aborta).toBeGreaterThan(-1)
    expect(aborta).toBeLessThan(bloque.indexOf('vault.create_secret'))
    expect(sql).toMatch(/pgp_sym_decrypt\(s\.datos_cifrados, public\.crm_salud_clave\(\)\)\)\s+from public\.crm_salud s limit 1/)
  })

  it('consentimientos: sin delete por la API, vigente por created_at, fecha no futura', () => {
    expect(sql).not.toMatch(/create\s+policy\s+\w+\s+on\s+public\.crm_consentimientos\s+for\s+delete/i)
    for (const m of sql.matchAll(/grant\s+([^;]+?)\s+on\s+table\s+([^;]+?)\s+to\s+([^;]+);/gi)) {
      if (/public\.crm_consentimientos\b/.test(m[2])) expect(m[1], m[0]).not.toMatch(/delete|\ball\b/i)
    }
    expect(cuerpo('crm_salud_guardar')).toMatch(/order by k\.created_at desc, k\.id desc/)
    expect(cuerpo('crm_salud_guardar')).not.toMatch(/order by k\.fecha/)
    const prep = cuerpo('crm_consentimientos_preparar')
    expect(prep).toMatch(/new\.fecha > current_date \+ 1/)
    expect(prep).toMatch(/new\.created_at := now\(\)/)
    expect(prep).toMatch(/new\.revocado_por := auth\.uid\(\)/)
  })

  it('bucket: carpeta de una cuenta persona y archivo_ruta en la carpeta de su cuenta', () => {
    for (const n of ['crm_consentimientos_leer', 'crm_consentimientos_subir']) {
      const m = new RegExp(`create policy ${n} on storage\\.objects([^;]*);`).exec(sql)![1]
      expect(m, n).toMatch(/c\.id::text = \(storage\.foldername\(name\)\)\[1\] and c\.tipo = 'persona'/)
    }
    expect(sql).toMatch(/create policy crm_consentimientos_leer on storage\.objects[^;]*\(\(select public\.has_perm\('edit_crm'\)\) or \(select public\.crm_perm_explicito\('ver_salud'\)\)\)/)
    expect(/create policy crm_consentimientos_subir on storage\.objects([^;]*);/.exec(sql)![1]).not.toMatch(/ver_salud/)
    expect(/create policy crm_consentimientos_update on public\.crm_consentimientos([^;]*);/.exec(sql)![1]).toMatch(/has_perm\('edit_crm'\)/)
    expect(sql).toMatch(/create policy crm_consentimientos_borrar on storage\.objects\s+for delete to authenticated\s+using \([^;]*public\.is_admin\(\)/)
    expect(sql).toMatch(/check \(archivo_ruta is null or left\(archivo_ruta, 37\) = cuenta_id::text \|\| '\/'\)/)
  })

  it('un contacto que cambia de cuenta se lleva sus actividades', () => {
    expect(sql).toMatch(/create trigger crm_mover_actividades after update of cuenta_id on public\.crm_contactos/)
    expect(cuerpo('crm_contacto_mover_actividades')).toMatch(/update public\.crm_actividades a set cuenta_id = new\.cuenta_id\s+where a\.contacto_id = new\.id/)
    expect(funciones(sql).find((x) => x.nombre === 'crm_contacto_mover_actividades')!.definer).toBe(true)
  })
})

describe('esquema: 22-catalogo', () => {
  const a = archivos.find((x) => x.nombre === '22-catalogo.sql')!
  const sql = a.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  const sentencias = sql.split(';').map((s) => s.trim())
  const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
  const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
  const s19 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 19) '))!

  // Tablas de un create table que declaran una columna producto_id y si el
  // mismo archivo les aplica productos_aplicar_linea
  const lineasSinContrato = (texto: string) =>
    [...texto.matchAll(/create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?(\w+)\s*\(([\s\S]*?)\);/gi)]
      .filter((m) => /(?:^|[(,\s])producto_id\s/i.test(m[2]))
      .map((m) => m[1])
      .filter((t) => !new RegExp(`productos_aplicar_linea\\(\\s*'public\\.${t}'`, 'i').test(texto))

  it('cada tabla del registro productos se crea en el archivo y lleva aplicar_politica_modulo', async () => {
    const { tablasDe } = await import('../modulos')
    const lista = tablasDe('productos')
    expect(lista.length).toBe(7)
    for (const t of lista) {
      expect(tablas(sql), t).toContain(t)
      expect(sql, t).toMatch(new RegExp(`select\\s+public\\.aplicar_politica_modulo\\('public\\.${t}',\\s*array\\['productos'\\]\\);`, 'i'))
    }
    expect(sql.search(/select\s+public\.aplicar_exigir_mfa\(\);/i)).toBeLessThan(sql.lastIndexOf('do $$'))
  })

  it('las únicas security definer son productos_preparar y productos_registrar_cambio', () => {
    expect(funciones(sql).filter((f) => f.definer).map((f) => f.nombre).sort()).toEqual(['productos_preparar', 'productos_registrar_cambio'])
    expect(sql).toMatch(/revoke\s+execute\s+on\s+function\s+public\.productos_aplicar_linea\(regclass, text, boolean\)\s+from\s+public,\s*anon,\s*authenticated,\s*service_role;/i)
    expect(sql).not.toMatch(/grant\s+execute\s+on\s+function\s+public\.productos_aplicar_linea/i)
  })

  it('productos_puede_leer, en su última definición entre 22 y sus correcciones, nombra los módulos que dependen directamente del catálogo', async () => {
    const { MODULOS } = await import('../modulos')
    const definiciones = archivos
      .filter((x) => /^22[a-z]?-/.test(x.nombre))
      .flatMap((x) => [...x.sql.matchAll(/create\s+or\s+replace\s+function\s+public\.productos_puede_leer\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/gi)].map((m) => m[1]))
    const ultima = definiciones[definiciones.length - 1]
    expect(ultima).toMatch(/where public\.puede_ver_app\(s\)/)
    const lista = [.../array\[([^\]]*)\]/.exec(ultima)![1].matchAll(/'([a-z0-9-]+)'/g)].map((m) => m[1])
    expect(lista[0]).toBe('productos')
    // Directos, no dependientesDe (transitiva: sumaría cartera por facturación)
    expect(lista.slice(1).sort()).toEqual(MODULOS.filter((m) => m.depende.includes('productos')).map((m) => m.slug).sort())
    expect(lista).not.toContain('cartera')
  })

  it('ningún archivo fuera de 22-catalogo.sql crea una tabla con producto_id sin productos_aplicar_linea', () => {
    expect(lineasSinContrato("create table if not exists public.x_lineas (id uuid, producto_id uuid not null);")).toEqual(['x_lineas'])
    expect(lineasSinContrato("create table if not exists public.x_lineas (id uuid,\n  producto_id uuid);\nselect public.productos_aplicar_linea('public.x_lineas', 'inventario', true);")).toEqual([])
    expect(lineasSinContrato('create table if not exists public.x (id uuid, otro_producto_id uuid);')).toEqual([])
    // Las de NO_LINEAS no son líneas (llevan llave pero no copian ni cuentan en
    // una unidad elegida) y la huella de un costo no lleva llave
    for (const x of archivos.filter((f) => f.nombre !== '22-catalogo.sql')) {
      expect(lineasSinContrato(x.sql).filter((t) => !NO_LINEAS.includes(t) && !HUELLAS.includes(t)), x.nombre).toEqual([])
    }
  })

  it('ningún grant ni política para anon y ninguna política abre con true', () => {
    for (const s of sentencias.filter((x) => /^(grant|create\s+policy)\b/i.test(x))) expect(s).not.toMatch(/\banon\b/i)
    expect(sql).not.toMatch(/using\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/with\s+check\s*\(\s*true\s*\)/i)
  })

  it('borrar productos, categorías, unidades y clases exige is_admin; leer, productos_puede_leer; el historial, puede_ver_app', () => {
    const del = [...sql.matchAll(/create\s+policy\s+\w+\s+on\s+public\.(productos\w*)\s+for\s+delete\s+([^;]*);/gi)]
    expect(del.map((m) => m[1]).sort()).toEqual(['productos', 'productos_categorias', 'productos_conversiones', 'productos_impuestos', 'productos_unidades'])
    for (const m of del) {
      if (m[1] === 'productos_conversiones') expect(m[2]).toMatch(/has_perm\('edit_productos'\)/)
      else expect(m[2], m[1]).toMatch(/\(select public\.is_admin\(\)\)/)
    }
    for (const t of ['productos', 'productos_categorias', 'productos_unidades', 'productos_conversiones', 'productos_impuestos']) {
      expect(sql, t).toMatch(new RegExp(`create policy ${t}_select on public\\.${t}\\s+for select to authenticated using \\(\\(select public\\.productos_puede_leer\\(\\)\\)\\);`))
    }
    expect(sql).toMatch(/create policy productos_cambios_select on public\.productos_cambios\s+for select to authenticated using \(\(select public\.puede_ver_app\('productos'\)\)\);/)
    expect(sql).not.toMatch(/create\s+policy\s+\w+\s+on\s+public\.productos_lineas\b/i)
    for (const accion of ['insert', 'update']) {
      expect(sql, accion).toMatch(new RegExp(`create policy productos_impuestos_${accion} on public\\.productos_impuestos\\s+for ${accion} to authenticated\\s+(?:using|with check) \\(\\(select public\\.is_admin\\(\\)\\)\\)`))
    }
  })

  it('unidades: sistema y codigo_dian fuera de los grants de la API; und no se borra ni se archiva', () => {
    const insert = /grant insert \(([^)]*)\) on table public\.productos_unidades to authenticated;/.exec(sql)![1]
    const update = /grant update \(([^)]*)\) on table public\.productos_unidades to authenticated;/.exec(sql)![1]
    for (const col of ['sistema', 'codigo_dian']) {
      expect(insert).not.toContain(col)
      expect(update).not.toContain(col)
    }
    expect(update).not.toContain('clave')
    expect(sql).toMatch(/grant select, delete on table public\.productos_unidades to authenticated;/)
    expect(cuerpo('productos_clave_inmutable')).toContain("hint = 'productos_sistema'")
    expect(sql).toContain("('und', 'Unidad', 'und', 0, true, 'sistema')")
  })

  it('código normalizado, único también entre archivados y de la serie producto con huecos y sin reinicio', () => {
    expect(sql).toContain("check (codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,39}$')")
    expect(sql).toContain('create unique index if not exists productos_codigo_unico on public.productos (codigo);')
    const preparar = cuerpo('productos_preparar')
    expect(preparar).toContain("upper(regexp_replace(new.codigo, '[[:space:]]', '', 'g'))")
    expect(preparar).toContain("public.series_siguiente('producto')")
    expect(preparar).toContain("hint = 'productos_codigo_serie'")
    expect(sql).toContain("insert into public.series (clave, prefijo, relleno, modo) values ('producto', 'P-', 5, 'con_huecos')")
    expect(sql).toMatch(/s\.clave = 'producto' and s\.modo = 'con_huecos' and s\.reinicio = 'nunca'/)
    // El simulacro de la importación no pide número a la serie
    expect(cuerpo('productos_importar')).toContain("'SIM-' || replace(gen_random_uuid()::text, '-', '')")
  })

  it('producto con vendible y comprable, precio de lista como par y una clase de impuesto', () => {
    expect(sql).toMatch(/vendible boolean not null default true,\s+comprable boolean not null default true,/)
    expect(sql).toMatch(/precio_lista public\.importe constraint productos_precio_lista_check check \(precio_lista is null or precio_lista >= 0\)/)
    expect(sql).toContain('constraint productos_precio_lista_moneda_check check ((precio_lista is null) = (precio_lista_moneda is null))')
    expect(sql).toMatch(/impuesto text not null constraint productos_impuesto_fkey references public\.productos_impuestos \(clave\) on delete restrict/)
    expect(cuerpo('productos_buscar')).toMatch(/p_uso = 'venta' and p\.vendible\) or \(p_uso = 'compra' and p\.comprable\)/)
    expect(cuerpo('productos_preparar')).toContain("hint = 'productos_moneda'")
  })

  it('semilla de clases colombianas con claves neutras y una sola predeterminada', () => {
    const semilla = /insert into public\.productos_impuestos \(clave[^;]*;/.exec(sql)![0]
    expect([...semilla.matchAll(/\('(\w+)', '[^']+', 'iva', '(\w+)', (\d+), (true|false), 'sistema'\)/g)].map((m) => [m[1], m[2], m[3], m[4]])).toEqual([
      ['iva_general', 'gravado', '19', 'true'],
      ['iva_reducido', 'gravado', '5', 'false'],
      ['iva_exento', 'exento', '0', 'false'],
      ['iva_excluido', 'excluido', '0', 'false'],
    ])
    expect(semilla).not.toMatch(/'iva_\d+'/)
    expect(semilla).toMatch(/on conflict do nothing;$/)
    expect(sql).toMatch(/create constraint trigger productos_impuestos_predeterminado after insert or update or delete on public\.productos_impuestos\s+deferrable initially deferred/)
  })

  it('las líneas: productos_aplicar_linea pone llaves restrict, columna generada, índice y trigger, y el trigger protege con un bloqueo compartido', () => {
    const aplicar = cuerpo('productos_aplicar_linea')
    expect(aplicar).toContain("('cantidad_base', 'numeric(18, 6) generated always as (round(cantidad * factor, 6)) stored'")
    expect(aplicar.match(/on delete restrict/g)?.length).toBe(3)
    expect(aplicar).toContain("create index if not exists %I on %I.%I (producto_id)', v_nombre || '_producto_idx'")
    expect(aplicar).toMatch(/insert into public\.productos_lineas \(tabla, modulo, con_impuesto\)/)
    expect(cuerpo('productos_linea_preparar')).toContain("pg_advisory_xact_lock_shared(hashtext('public.productos'), hashtext(new.producto_id::text))")
    expect(cuerpo('productos_preparar')).toContain("pg_advisory_xact_lock(hashtext('public.productos'), hashtext(new.id::text))")
    expect(cuerpo('productos_conversiones_validar')).toMatch(/for share;/)
    expect(cuerpo('productos_categorias_validar')).toContain("pg_advisory_xact_lock(hashtext('public.productos_categorias'))")
  })

  it('escribir exige leer; el alta sin permiso falla antes de la serie; código fijo en archivados y con líneas; sin truncate; nombre repetido por índice', () => {
    for (const t of ['productos', 'productos_categorias', 'productos_unidades', 'productos_conversiones']) {
      for (const accion of ['insert', 'update']) {
        const p = new RegExp(`create policy ${t}_${accion} on public\\.${t}\\s+([^;]*);`).exec(sql)![1]
        expect(p.match(/\(select public\.has_perm\('edit_productos'\)\) and \(select public\.productos_puede_leer\(\)\)/g)?.length, `${t} ${accion}`).toBe(accion === 'insert' ? 1 : 2)
      }
    }
    const preparar = cuerpo('productos_preparar')
    expect(preparar.indexOf("not (public.has_perm('edit_productos') and public.productos_puede_leer())")).toBeLessThan(preparar.indexOf("series_siguiente('producto')"))
    expect(preparar).toContain("hint = 'productos_codigo_archivado'")
    expect(preparar).toContain("hint = 'productos_codigo_en_uso'")
    expect(preparar).toContain('join pg_catalog.pg_class k on k.oid = l.tabla::oid')
    expect(sql).toMatch(/revoke truncate on table public\.productos, public\.productos_categorias, public\.productos_unidades, public\.productos_conversiones,\s+public\.productos_impuestos from service_role;/)
    expect(sql).toContain('create index if not exists productos_nombre_normalizado_idx on public.productos (nombre_normalizado) where archivado_en is null;')
    expect(cuerpo('productos_importar')).toContain('p.nombre_normalizado = ')
  })

  it('verificar.sql trae las comprobaciones 19 a 26 de Productos, OMITIDO si no está instalado', () => {
    for (let n = 19; n <= 26; n++) expect(verificar, String(n)).toMatch(new RegExp(`select ${n},\\s+'productos: `))
    expect(verificar.match(/'Productos no está instalado \(22-catalogo\.sql\)'/g)?.length).toBe(8)
    expect(verificar).toMatch(/to_regclass\('public\.productos'\) is not null as existe/)
  })

  it('la sección 19 de rls-simulacion sale OMITIDO sin 22-catalogo.sql y trae los casos del diseño', () => {
    expect(s19).toContain('OMITIDO 19    productos · falta 22-catalogo.sql')
    for (let n = 1; n <= 32; n++) expect(s19, `19.${n}`).toContain(`'19.${n}${n < 10 ? '  ' : ' '}`)
    expect(s19).toContain("perform public.productos_aplicar_linea('public.prueba_rls_lineas', 'inventario', true);")
    expect(s19).toContain('set constraints public.productos_impuestos_predeterminado immediate;')
    expect(s19.match(/set constraints public\.productos_impuestos_predeterminado deferred;/g)?.length).toBe(2)
    expect(s19).toContain('generate_series(1, 501)')
    expect(s19).toMatch(/when v = 'terminó 500' and v_ms < 6000 then 'OK/)
  })
})

describe('esquema: correcciones con letra (06b, 21b)', () => {
  const de = (nombre: string) => archivos.find((a) => a.nombre === nombre)

  // Postgres rechaza una cota de repetición mayor de 255 (SQLSTATE 2201B) y
  // lo hace al evaluar la expresión, no al crear el check: se ve aquí.
  // Devuelve las cotas {n} o {n,m} con algún número mayor de 255 dentro del
  // literal que sigue a ~, ~*, !~ o !~*.
  const cotasInvalidas = (sql: string) =>
    [...sql.matchAll(/~\*?\s*E?'((?:[^']|'')*)'/g)].flatMap((m) =>
      [...m[1].matchAll(/\{(\d+)(?:,(\d*))?\}/g)].filter((c) => Number(c[1]) > 255 || Number(c[2] ?? 0) > 255).map((c) => c[0]),
    )

  it('el lector de cotas encuentra las mayores de 255 y deja pasar las demás', () => {
    expect(cotasInvalidas(`check (a ~ '^x{1,1000}$')`)).toEqual(['{1,1000}'])
    expect(cotasInvalidas(`where a !~* '^x{256}y{2,}z{0,255}$'`)).toEqual(['{256}'])
    expect(cotasInvalidas(`check (a ~ '^[0-9a-f]{64}$' and b ~ '^x{1,255}$')`)).toEqual([])
  })

  it.each(archivos.map((a) => [a.nombre, a] as const))('%s no usa cotas de repetición mayores de 255 en una expresión regular', (_n, a) => {
    // Excepción única: 06-avisos.sql está aplicado y no se edita; lo corrige 06b
    if (a.nombre === '06-avisos.sql') expect(cotasInvalidas(a.sql)).toEqual(['{1,1000}'])
    else expect(cotasInvalidas(a.sql)).toEqual([])
  })

  it('06b existe, va después de 06 y redefine el check del endpoint con el largo fuera de la expresión', () => {
    const nombres = archivos.map((a) => a.nombre)
    expect(nombres.indexOf('06b-avisos-endpoint.sql')).toBe(nombres.indexOf('06-avisos.sql') + 1)
    const sql = de('06b-avisos-endpoint.sql')!.sql
    const quita = sql.indexOf('alter table public.push_subscriptions drop constraint if exists push_subscriptions_endpoint_https;')
    const crea = sql.indexOf(
      "alter table public.push_subscriptions add constraint push_subscriptions_endpoint_https\n  check (endpoint ~ '^https://[^[:space:]]+$' and char_length(endpoint) <= 1008);",
    )
    expect(quita).toBeGreaterThan(-1)
    expect(crea).toBeGreaterThan(quita)
    expect(sql).toMatch(/to_regclass\('public\.push_subscriptions'\) is null then\s+raise exception '06b-avisos-endpoint detenido: falta 06-avisos\.sql'/)
    // La verificación evalúa el check guardado: un patrón inválido aborta el archivo
    const verificacion = sql.slice(sql.lastIndexOf('do $$'))
    expect(verificacion).toMatch(/pg_get_expr\(k\.conbin, k\.conrelid\)/)
    expect(verificacion).toMatch(/execute 'select bool_and\(\(' \|\| v_check \|\| '\) = t\.esperado\)/)
    expect(verificacion).toContain("'https://push.ejemplo.test/x'")
  })

  it('21b redefine crm_consentimientos_preparar igual que 21 salvo el reloj: clock_timestamp() en created_at y revocado_en', () => {
    const definicion = (sql: string) => /create or replace function public\.crm_consentimientos_preparar\(\)[\s\S]*?\$\$;/.exec(sql)![0]
    const original = definicion(de('21-crm.sql')!.sql)
    const nueva = definicion(de('21b-crm-consentimiento-reloj.sql')!.sql)
    expect(original.match(/now\(\)/g)?.length).toBe(2)
    expect(nueva).toBe(original.split('now()').join('clock_timestamp()'))
    expect(nueva).toContain('new.created_at := clock_timestamp();')
    expect(nueva).toContain('new.revocado_en := clock_timestamp();')
    const sql = de('21b-crm-consentimiento-reloj.sql')!.sql
    expect(funciones(sql).map((f) => [f.nombre, f.definer, f.esTrigger])).toEqual([['crm_consentimientos_preparar', false, true]])
    expect(sql).toMatch(/to_regprocedure\('public\.crm_consentimientos_preparar\(\)'\) is null then\s+raise exception '21b-crm-consentimiento-reloj detenido: falta 21-crm\.sql'/)
    expect(sql.slice(sql.lastIndexOf('do $$'))).toMatch(/position\('now\(\)' in v_src\) > 0/)
  })

  it('una corrección con letra de un módulo lleva el número del archivo de su módulo', async () => {
    const { MODULOS } = await import('../modulos')
    const numeros = new Set(MODULOS.flatMap((m) => (m.sql ? [m.sql.slice(0, 2)] : [])))
    for (const a of archivos) {
      const m = /^(\d{2})[a-z]-/.exec(a.nombre)
      if (m && Number(m[1]) > 9) expect(numeros.has(m[1]), a.nombre).toBe(true)
    }
  })
})

describe('esquema: 01b-ultimo-administrador (BL-10)', () => {
  const a = archivos.find((x) => x.nombre === '01b-ultimo-administrador.sql')!
  const sql = a.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')

  it('es del núcleo y va justo después de 01-seguridad.sql', () => {
    const nombres = archivos.map((x) => x.nombre)
    expect(nombres.indexOf('01b-ultimo-administrador.sql')).toBe(nombres.indexOf('01-seguridad.sql') + 1)
    expect(sql).toMatch(/to_regclass\('public\.user_roles'\) is null[\s\S]*?raise exception '01b-ultimo-administrador detenido: falta 00-base\.sql'/)
  })

  it('los triggers cubren update, delete y truncate de user_roles y delete y es_servicio de profiles', () => {
    expect(sql).toMatch(/create trigger user_roles_ultimo_admin\s+before update or delete on public\.user_roles\s+for each row execute function public\.guarda_ultimo_admin\(\);/)
    expect(sql).toMatch(/create trigger user_roles_ultimo_admin_vaciar\s+before truncate on public\.user_roles\s+for each statement execute function public\.guarda_ultimo_admin\(\);/)
    expect(sql).toMatch(/create trigger profiles_ultimo_admin\s+before update of es_servicio or delete on public\.profiles\s+for each row execute function public\.guarda_perfil_admin\(\);/)
    // Después del freno de es_servicio de 00-base (orden alfabético de los BEFORE)
    expect('profiles_guard_role' < 'profiles_ultimo_admin').toBe(true)
  })

  it('el último administrador no tiene atajo: ni la service role ni el SQL Editor lo retiran', () => {
    const g = cuerpo('guarda_ultimo_admin')
    expect(g).not.toMatch(/auth\.uid\(\)\s+is\s+null/i)
    expect(g).not.toMatch(/service_role|current_user|session_user/i)
    expect(g).toMatch(/if not public\.quedan_otros_admins\(old\.user_id\) then\s+raise exception[^;]*hint = 'ultimo_admin'/)
    expect(g).toMatch(/auth\.uid\(\) is not null and old\.user_id = auth\.uid\(\) then\s+raise exception[^;]*hint = 'admin_propio'/)
    expect(g).toMatch(/if tg_op = 'TRUNCATE' then\s+if public\.quedan_otros_admins\(null\) then/)
    const p = cuerpo('guarda_perfil_admin')
    expect(p).toMatch(/auth\.uid\(\) is not null and old\.id = auth\.uid\(\) then\s+raise exception[^;]*hint = 'borrar_propio'/)
    expect(p).toMatch(/new\.es_servicio and not old\.es_servicio\s+and public\.is_admin\(old\.id\) and not public\.quedan_otros_admins\(old\.id\)/)
  })

  it('solo cuentan los administradores sin es_servicio y las bajas simultáneas van en fila', () => {
    const q = cuerpo('quedan_otros_admins')
    expect(q).toMatch(/pg_advisory_xact_lock/)
    expect(q.indexOf('pg_advisory_xact_lock')).toBeLessThan(q.indexOf('return exists'))
    expect(q).toMatch(/ur\.role = 'admin'\s+and not p\.es_servicio\s+and ur\.user_id is distinct from p_excluir/)
    const fs = funciones(sql)
    expect(fs.map((f) => [f.nombre, f.definer, f.esTrigger])).toEqual([
      ['quedan_otros_admins', false, false],
      ['guarda_ultimo_admin', true, true],
      ['guarda_perfil_admin', true, true],
    ])
    expect(revocaA(sql, 'quedan_otros_admins', 'public,\\s*anon,\\s*authenticated')).toBe(true)
    expect(sql).not.toMatch(/grant\s+execute/i)
  })

  it('Miembros muestra legible cada rechazo que puede ver: admin_propio y ultimo_admin', async () => {
    const { mensajeErrorRol } = await import('../data')
    const hints = [...sql.matchAll(/hint = '(\w+)'/g)].map((m) => m[1])
    expect(new Set(hints)).toEqual(new Set(['ultimo_admin', 'admin_propio', 'borrar_propio']))
    expect(mensajeErrorRol({ code: '42501', hint: 'admin_propio' }, true)).toMatch(/tu propio rol admin/)
    expect(mensajeErrorRol({ code: '42501', hint: 'ultimo_admin' }, true)).toMatch(/último administrador/)
    expect(mensajeErrorRol({ code: '42501' }, true)).toBe('No se pudo quitar el rol.')
    expect(mensajeErrorRol(new Error('x'), false)).toMatch(/asignar/)
  })

  it('verificar.sql comprueba que los tres triggers existen y están activos', () => {
    expect(verificar).toContain("'guarda del último administrador en user_roles y profiles'")
    expect(verificar).toContain("array['user_roles_ultimo_admin', 'user_roles_ultimo_admin_vaciar', 'profiles_ultimo_admin']")
    expect(verificar).toMatch(/t\.tgenabled <> 'D'/)
  })
})

describe('esquema: 21c-crm-exportar (BL-12)', () => {
  const sql = archivos.find((x) => x.nombre === '21c-crm-exportar.sql')!.sql
  const crm = archivos.find((x) => x.nombre === '21-crm.sql')!.sql
  const cuerpo = (s: string, nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(s)![1]
  const columnas = (s: string, nombre: string) =>
    new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)\\s*returns\\s+table\\s*\\(([^)]*)\\)`, 'i').exec(s)![1].split(',').map((c) => c.trim())

  it('crm_exportar es security invoker, exige exportar_crm antes de leer y lee solo por crm_buscar', () => {
    const f = funciones(sql).find((x) => x.nombre === 'crm_exportar')!
    expect(f.definer).toBe(false)
    expect(f.cabecera).toMatch(/security\s+invoker/i)
    const c = cuerpo(sql, 'crm_exportar')
    const permiso = c.search(/if not public\.has_perm\('exportar_crm'\) then\s+raise exception[^;]*errcode = '42501', hint = 'crm_exportar'/)
    expect(permiso).toBeGreaterThan(-1)
    expect(permiso).toBeLessThan(c.indexOf('public.crm_buscar'))
    expect([...c.matchAll(/from\s+(public\.\w+)/gi)].map((m) => m[1])).toEqual(['public.crm_buscar', 'public.crm_buscar'])
    expect(c).toMatch(/for i in 0 \.\. 49 loop/)
    expect(c).toMatch(/insert into public\.audit_log \(user_id, action, detail, entity, origen\)\s+values \(auth\.uid\(\), 'crm\.exportar', 'Exportó ' \|\| v_total \|\| ' cuentas'/)
    expect(sql).toMatch(/revoke execute on function public\.crm_exportar\(text, text, text, text, uuid, text, boolean\) from public, anon;/)
    expect(sql).toMatch(/grant execute on function public\.crm_exportar\(text, text, text, text, uuid, text, boolean\) to authenticated;/)
  })

  // PostgREST corta en su «Max rows» (1000 por defecto) toda respuesta de
  // varias filas, también la de una función, sin avisar: la exportación
  // devuelve un solo jsonb y se niega antes que entregar la lista cortada
  it('crm_exportar devuelve un solo jsonb, se niega con más de 10 000 y comprueba el total antes de auditar', () => {
    const f = funciones(sql).find((x) => x.nombre === 'crm_exportar')!
    expect(f.cabecera).toMatch(/^\s*returns\s+jsonb\s/i)
    expect(f.cabecera).not.toMatch(/returns\s+(setof|table)\b/i)
    const c = cuerpo(sql, 'crm_exportar')
    const tope = c.search(/if v_total > 10000 then\s+raise exception[^;]*errcode = '54000', hint = 'crm_exportar_tope'/)
    const bucle = c.indexOf('for i in 0 .. 49 loop')
    const cambio = c.search(/if jsonb_array_length\(v_filas\) <> v_total then\s+raise exception[^;]*hint = 'crm_exportar_cambio'/)
    const auditoria = c.indexOf('insert into public.audit_log')
    expect(tope).toBeGreaterThan(-1)
    expect(tope).toBeLessThan(bucle)
    expect(cambio).toBeGreaterThan(bucle)
    expect(cambio).toBeLessThan(auditoria)
    expect(c).toMatch(/return jsonb_build_object\('total', v_total, 'filas', v_filas\);/)
    // 50 páginas de 200 cubren el tope: ninguna fila se queda fuera
    expect(c).toMatch(/p_archivadas, 200, i \* 200\) with ordinality b/)
    expect(c).toMatch(/jsonb_agg\(to_jsonb\(b\) - 'total' - 'ordinality' order by b\.ordinality\)/)
  })

  // PP-DEC-19: nada de salud en ninguna exportación
  it('la exportación no lleva salud: las filas son las de crm_buscar, que no tiene salud, y nada de salud en el código', () => {
    expect(columnas(crm, 'crm_buscar').join(' ')).not.toMatch(/salud|cifrad/i)
    expect(cuerpo(sql, 'crm_exportar')).not.toMatch(/salud/i)
  })

  it('la semilla da exportar_crm a los roles con app_crm, salvo admin, sin repetirlo', () => {
    expect(sql).toMatch(/update public\.roles\s+set permissions = array_append\(permissions, 'exportar_crm'\)\s+where name <> 'admin'\s+and 'app_crm' = any \(permissions\)\s+and not \('exportar_crm' = any \(permissions\)\);/)
  })

  it('exportar_crm está en el registro, en el catálogo del shell y fuera de los solo-admin', async () => {
    const { moduloPorSlug } = await import('../modulos')
    const { PERMISSIONS, PERMISOS_SOLO_ADMIN } = await import('../../types')
    expect(moduloPorSlug('crm')!.permisos.map((p) => p.clave)).toContain('exportar_crm')
    expect(PERMISSIONS.map((p) => p.key)).toContain('exportar_crm')
    expect(PERMISOS_SOLO_ADMIN).not.toContain('exportar_crm')
  })

  it('la pantalla exporta solo por crm_exportar y el botón pide exportar_crm', () => {
    const raiz = fileURLToPath(new URL('../../../src/modulos/crm/', import.meta.url))
    const datos = readFileSync(raiz + 'lib/datos.ts', 'utf8')
    const exportar = readFileSync(raiz + 'paginas/Exportar.tsx', 'utf8')
    const cuentas = readFileSync(raiz + 'paginas/Cuentas.tsx', 'utf8')
    expect(datos).toMatch(/supabase\.rpc\('crm_exportar', filtros\)\s+if \(error\) throw error\s+return filasExportadas\(data\)/)
    expect(datos).not.toMatch(/logAction\('crm\.exportar'/)
    expect(exportar).toMatch(/cuentasParaExportar\(filtros\)/)
    expect(exportar).not.toMatch(/buscarCuentas|todasLasCuentas|rpc\(/)
    expect(cuentas).toMatch(/const puedeExportar = hasPerm\('exportar_crm'\)/)
    expect(cuentas).toMatch(/\{p\.puedeExportar && \(\s+<button[^>]*onClick=\{p\.alExportar\}/)
  })

  it('verificar.sql comprueba crm_exportar si el CRM está instalado', () => {
    const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
    expect(verificar).toContain("'crm_exportar exige exportar_crm, sin security definer ni salud, devuelve un jsonb'")
    expect(verificar).toMatch(/or proretset or prorettype <> 'jsonb'::regtype/)
    expect(verificar).toMatch(/position\('has_perm\(''exportar_crm''\)' in prosrc\) = 0\) then 'DIFIERE'/)
  })
})

describe('esquema: 02b-auditoria-freno', () => {
  const sql = archivos.find((x) => x.nombre === '02b-auditoria-freno.sql')!.sql
  // La lista vigente es la de la última definición de audit_log_freno() entre
  // 02b y los archivos del núcleo que la redefinen (02d y 02e)
  const definiciones = archivos
    .filter((x) => /^02[a-z]-/.test(x.nombre))
    .flatMap((x) => [...x.sql.matchAll(/create\s+or\s+replace\s+function\s+public\.audit_log_freno\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/gi)].map((m) => m[1]))
  const cuerpo = definiciones[definiciones.length - 1]
  const exentas = [...cuerpo.matchAll(/when '([\w.]+)' then '(\w+)\\\(([^']*)\\\)'/g)].map((m) => ({ accion: m[1], funcion: m[2], tipos: m[3] }))

  it('02b y 02c van justo después de 02-auditoria.sql', () => {
    const nombres = archivos.map((x) => x.nombre)
    const desde = nombres.indexOf('02-auditoria.sql') + 1
    expect(nombres.slice(desde, desde + 2)).toEqual(['02b-auditoria-freno.sql', '02c-seguridad-resumen.sql'])
  })

  it('frena solo las filas cliente con sesión, sella created_at y limita a 300 por hora y miembro', () => {
    expect(sql).toMatch(/create trigger audit_log_freno\s+before insert on public\.audit_log\s+for each row execute function public\.audit_log_freno\(\);/)
    expect(cuerpo).toMatch(/if new\.origen <> 'cliente' or auth\.uid\(\) is null then\s+return new;\s+end if;\s+new\.created_at := now\(\);/)
    expect(cuerpo).toMatch(/if public\.rate_limit_hit\('audit:' \|\| auth\.uid\(\)::text, 3600, 300\) then\s+raise exception[^;]*errcode = '42501', hint = 'auditoria_limite'/)
  })

  it('la exención pide la acción y la función en la pila, no la acción sola', () => {
    expect(exentas.map((e) => e.accion)).toEqual(['estados.transicion', 'crm.exportar', 'productos.importar', 'terceros.importar', 'terceros.exportar'])
    expect(cuerpo).toMatch(/get diagnostics v_pila = pg_context;/)
    expect(cuerpo.match(/return new;/g)?.length).toBe(3)
    expect(cuerpo).toMatch(/elsif v_pila ~ \('\\n\[\^\\n\\t" \]\+ \[\^\\n\\t" \]\+ \(public\\\.\)\?' \|\| v_firma \|\| ' \[\^\\n"\]\* \[0-9\]\+ '\) then\s+return new;/)
  })

  it('con una homónima fuera de public no hay exención, y verificar.sql vigila las funciones de la lista vigente', () => {
    expect(cuerpo).toMatch(/p\.proname = v_nombre and p\.pronamespace <> 'public'::pg_catalog\.regnamespace\) then\s+v_motivo :=[\s\S]*?\belsif v_pila ~/)
    const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
    // La 28 saca la lista del cuerpo vigente: sin lista fija que se desalinee
    const h28 = /homonimas_28 as \(([\s\S]*?)\n\),/.exec(verificar)![1]
    expect(h28).toContain("regexp_matches(f.prosrc, 'then ''([a-z_]+)\\\\\\(', 'g')")
    expect(h28).toContain("f.oid = to_regprocedure('public.audit_log_freno()')")
    expect(h28).not.toMatch(/'aplicar_transicion'/)
    // La misma expresión saca las cinco funciones del cuerpo vigente
    expect([...cuerpo.matchAll(/then '([a-z_]+)\\\(/g)].map((m) => m[1])).toEqual(exentas.map((e) => e.funcion))
  })

  // Una función nueva que escriba la auditoría con la sesión, o una firma que
  // cambie, quedaría sujeta al tope sin que nadie lo note
  it('cada función que escribe auditoría de cliente está en la lista, con su firma', () => {
    const escriben = archivos.flatMap((a) =>
      [...a.sql.matchAll(/create or replace function public\.(\w+)\([\s\S]*?\bas \$\$([\s\S]*?)\$\$/gi)]
        .filter((m) => /insert into public\.audit_log\b/i.test(m[2]) && !/'base'/.test(m[2]))
        .map((m) => ({ funcion: m[1], archivo: a })))
    expect(escriben.map((e) => e.funcion).sort()).toEqual(exentas.map((e) => e.funcion).sort())
    for (const { funcion, archivo } of escriben) {
      const e = exentas.find((x) => x.funcion === funcion)!
      const revoca = new RegExp(`revoke execute on function public\\.${funcion}\\(([^)]*)\\)`).exec(archivo.sql)![1]
      expect(e.tipos, funcion).toBe(revoca.replace(/\s/g, ''))
      expect(archivo.sql, funcion).toContain(`'${e.accion}'`)
    }
  })

  it('la sección 20 de rls-simulacion prueba la 301, la acción suplantada y 400 operaciones de cada función', () => {
    const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
    const s20 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 20) '))!
    expect(s20).toContain('OMITIDO 20    freno de la auditoría · falta 02b-auditoria-freno.sql')
    for (let n = 1; n <= 9; n++) expect(s20, `20.${n}`).toContain(`'20.${n}  `)
    // 20.9: comentario sangrado y otro en la columna 0 dentro de la sentencia
    expect(s20).toMatch(/insert into public\.audit_log \(user_id, action\)\n {6,}-- PL\/pgSQL function productos_importar\(jsonb,boolean\) line 1 at PERFORM\n-- productos_importar\(jsonb,boolean\) line 1 at PERFORM\n {2,}values \(auth\.uid\(\), 'productos\.importar'\);/)
    expect(s20).toContain("case when v = '42501 auditoria_limite' then 'OK      ' else 'FALLA   ' end || '20.9  ")
    expect(s20).toContain('for i in 1..300 loop')
    expect(s20).toContain('for i in 1..200 loop')
    expect(s20.match(/for i in 1\.\.400 loop/g)?.length).toBe(2)
  })
})

describe('esquema: 09d-bloqueo', () => {
  const sql = archivos.find((x) => x.nombre === '09d-bloqueo.sql')!.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
  const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
  const s21 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 21) '))!

  it('va después de 09c y es del núcleo', () => {
    const nombres = archivos.map((x) => x.nombre)
    expect(nombres.indexOf('09d-bloqueo.sql')).toBe(nombres.indexOf('09c-estados.sql') + 1)
    expect(verificar).toMatch(/'modulos_instalacion', 'bloqueos',/)
  })

  it('bloqueos: solo ámbito global, motivo de 3 a 300, sin update ni delete para la API ni la service role', () => {
    expect(tablas(sql)).toEqual(['bloqueos'])
    expect(sql).toContain("constraint bloqueos_ambito_check check (ambito in ('global'))")
    expect(sql).toContain('check (char_length(btrim(motivo)) between 3 and 300)')
    expect(sql).toMatch(/revoke all on table public\.bloqueos from anon, authenticated, service_role;/)
    expect(sql).not.toMatch(/grant\s+[^;]*(?:update|delete|all)[^;]*on\s+table\s+public\.bloqueos/i)
    expect(sql).toMatch(/create policy bloqueos_insert on public\.bloqueos\s+for insert to authenticated\s+with check \(\(select public\.is_admin\(\)\)\);/)
    expect(sql).not.toMatch(/create\s+policy\s+\w+\s+on\s+public\.bloqueos\s+for\s+(?:update|delete|all)/i)
  })

  it('el sello toma el bloqueo exclusivo antes de sellar con clock_timestamp y rechaza una fecha futura', () => {
    const c = cuerpo('bloqueos_sellar')
    const bloqueo = c.indexOf("perform pg_advisory_xact_lock(hashtext('public.bloqueos'));")
    expect(bloqueo).toBeGreaterThan(-1)
    expect(bloqueo).toBeLessThan(c.indexOf('new.created_at := clock_timestamp();'))
    expect(c).toContain('new.autor_id := auth.uid();')
    expect(c).toContain("hint = 'bloqueo_futuro'")
    expect(sql).toMatch(/create trigger bloqueos_sellar before insert on public\.bloqueos/)
  })

  it('bloqueo_exigir es volatile e invoker, toma el compartido de la misma llave y falla cerrado', () => {
    expect(sql).toMatch(/function public\.bloqueo_exigir\(p_fecha date, p_ambito text default 'global'\)\s+returns void language plpgsql volatile security invoker/)
    const c = cuerpo('bloqueo_exigir')
    expect(c.indexOf("perform pg_advisory_xact_lock_shared(hashtext('public.bloqueos'));")).toBeLessThan(c.indexOf('from public.bloqueos b'))
    expect(c).toMatch(/if p_fecha is null then\s+raise exception[^;]*hint = 'bloqueo_periodo'/)
    expect(c).toMatch(/p_fecha <= v_fecha/)
    expect(c).toContain("hint = 'bloqueo_ambito'")
    expect(funciones(sql).filter((f) => f.definer)).toEqual([])
  })

  it('verificar.sql trae la 29 y la simulación la sección 21 con sus casos', () => {
    expect(verificar).toMatch(/select 29,\s+'fecha de bloqueo: /)
    expect(verificar).toContain("'09d-bloqueo.sql no está aplicado'")
    expect(s21).toContain('OMITIDO 21    fecha de bloqueo · falta 09d-bloqueo.sql')
    for (let n = 1; n <= 7; n++) expect(s21, `21.${n}`).toContain(`'21.${n}  `)
  })
})

describe('esquema: 24-inventario', () => {
  const sql = archivos.find((x) => x.nombre === '24-inventario.sql')!.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  const sentencias = sql.split(';').map((s) => s.trim())
  const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
  const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
  const s22 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 22) '))!

  it('cada tabla del registro inventario se crea en el archivo y lleva aplicar_politica_modulo', async () => {
    const { tablasDe, moduloPorSlug } = await import('../modulos')
    const lista = tablasDe('inventario')
    expect(lista.length).toBe(10)
    expect(moduloPorSlug('inventario')!.sql).toBe('24-inventario.sql')
    expect(tablas(sql).sort()).toEqual([...lista].sort())
    for (const t of lista) {
      expect(sql, t).toMatch(new RegExp(`select\\s+public\\.aplicar_politica_modulo\\('public\\.${t}',\\s*array\\['inventario'\\]\\);`, 'i'))
    }
    expect(sql.search(/select\s+public\.aplicar_exigir_mfa\(\);/i)).toBeLessThan(sql.lastIndexOf('do $$'))
  })

  it('las únicas security definer son las tres del diseño y ninguna empieza por productos_', () => {
    const definer = funciones(sql).filter((f) => f.definer).map((f) => f.nombre).sort()
    expect(definer).toEqual(['inventario_anular', 'inventario_producto_validar', 'inventario_publicar'])
    expect(funciones(sql).filter((f) => f.nombre.startsWith('productos_'))).toEqual([])
    expect(sql).toMatch(/revoke execute on function public\.inventario_aplicar\(uuid, boolean, text\) from public, anon, authenticated, service_role;/)
    expect(sql).not.toMatch(/grant\s+execute\s+on\s+function\s+public\.inventario_aplicar/i)
  })

  it('publicar y anular comprueban sesión, módulo, permiso y segundo factor antes de llamar a inventario_aplicar', () => {
    for (const f of ['inventario_publicar', 'inventario_anular']) {
      const c = cuerpo(f)
      const guarda = c.indexOf("auth.uid() is null or not public.has_modulo('inventario') or not public.puede_ver_app('inventario')")
      expect(guarda, f).toBeGreaterThan(-1)
      expect(c, f).toMatch(/not public\.has_perm\('publicar_inventario'\) or not public\.mfa_ok\(\)/)
      expect(guarda, f).toBeLessThan(c.indexOf('public.inventario_aplicar('))
    }
    expect(cuerpo('inventario_anular')).toContain("hint = 'inventario_motivo'")
  })

  it('inventario_lineas pasa por productos_aplicar_linea y su validación va entre productos_linea_preparar y el sello', () => {
    expect(sql).toContain("select public.productos_aplicar_linea('public.inventario_lineas', 'inventario', false);")
    const nombre = /create trigger (\w+) before insert or update or delete on public\.inventario_lineas\b/.exec(sql)![1]
    expect(nombre > 'productos_linea_preparar').toBe(true)
    expect(nombre < 'zy_estados_guardia').toBe(true)
    expect(cuerpo('inventario_linea_validar')).toContain('v_base := round(new.cantidad * new.factor, 6);')
    expect(cuerpo('inventario_linea_validar')).toMatch(/where k\.id = v_documento for share;/)
  })

  it('NO_LINEAS es la misma lista en verificar.sql y aquí', () => {
    const bloque = /no_lineas as \(([\s\S]*?)\n\),/.exec(verificar)![1]
    expect([...bloque.matchAll(/\('(\w+)'\)/g)].map((m) => m[1]).sort()).toEqual([...NO_LINEAS].sort())
    expect(verificar).toMatch(/not exists \(select 1 from no_lineas nl where to_regclass\('public\.' \|\| nl\.tabla\) = k\.conrelid\)/)
  })

  it('ningún grant ni política para anon, ninguna política abre con true y el libro no se escribe desde la API', () => {
    for (const s of sentencias.filter((x) => /^(grant|create\s+policy)\b/i.test(x))) expect(s).not.toMatch(/\banon\b/i)
    expect(sql).not.toMatch(/using\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/with\s+check\s*\(\s*true\s*\)/i)
    for (const t of ['inventario_movimientos', 'inventario_movimientos_valor', 'inventario_saldos', 'inventario_costos']) {
      expect(sql, t).not.toMatch(new RegExp(`grant\\s+(?!select\\b)[^;]*on\\s+table\\s+(?:[\\w.]+,\\s*)*public\\.${t}\\b`, 'i'))
      expect(sql, t).not.toMatch(new RegExp(`create\\s+policy\\s+\\w+\\s+on\\s+public\\.${t}\\s+for\\s+(?:insert|update|delete|all)`, 'i'))
    }
    const docs = /grant update \(([^)]*)\) on table public\.inventario_documentos to authenticated;/.exec(sql)![1]
    for (const c of ['estado', 'numero', 'tipo', 'origen', 'publicado_en', 'anulado_en']) expect(docs).not.toMatch(new RegExp(`\\b${c}\\b`))
    expect(sql).toMatch(/create trigger inventario_libro_inmutable before update or delete on public\.inventario_movimientos\s/)
    expect(sql).toMatch(/create trigger inventario_libro_inmutable before update or delete on public\.inventario_movimientos_valor\s/)
  })

  it('el costo vive en tablas propias que solo se leen con ver_costos', () => {
    for (const t of ['inventario_costos', 'inventario_movimientos_valor', 'inventario_lineas_costos']) {
      expect(sql, t).toMatch(new RegExp(`create policy ${t}_select on public\\.${t}\\s+for select to authenticated using \\(\\(select public\\.has_perm\\('ver_costos'\\)\\) and \\(select public\\.puede_ver_app\\('inventario'\\)\\)\\);`))
    }
  })

  it('inventario_aplicar bloquea en orden fijo, exige la fecha de bloqueo y traduce la espera', () => {
    const c = cuerpo('inventario_aplicar')
    const orden = ['from public.inventario_documentos k where k.id = p_id for update', 'order by l.orden, l.id for update',
                   'order by k.id for share loop', 'order by c.producto_id for update', 'on conflict (producto_id, codigo) do nothing',
                   'order by s.producto_id, s.bodega_id, s.lote_id\n     for update']
    const pos = orden.map((x) => c.indexOf(x))
    for (const [i, p] of pos.entries()) expect(p, orden[i]).toBeGreaterThan(-1)
    expect([...pos].sort((a, b) => a - b)).toEqual(pos)
    expect(c.indexOf("perform public.bloqueo_exigir(d.fecha, 'global');")).toBeLessThan(c.indexOf('insert into public.inventario_movimientos'))
    expect(c).toMatch(/exception\s+when lock_not_available or deadlock_detected then\s+raise exception[\s\S]*?errcode = sqlstate, hint = 'inventario_ocupado'/)
    expect(c).toContain("public.series_siguiente('inventario_' || d.tipo, d.fecha)")
    expect(c).toContain("perform public.aplicar_transicion('inventario_documento', p_id, 'borrador', 'publicado');")
    expect(c).toContain("perform public.aplicar_transicion('inventario_documento', p_id, 'publicado', 'anulado');")
    // Negativas solo con true en JSON: cualquier otro valor es falso
    expect(c).toContain("coalesce((i.ajustes #> '{inventario,negativas}') = 'true'::jsonb, false)")
  })

  it('las publicaciones y anulaciones no escriben audit_log por su cuenta (la transición ya está exenta del freno)', () => {
    for (const f of ['inventario_aplicar', 'inventario_publicar', 'inventario_anular', 'inventario_importar_conteo']) {
      expect(cuerpo(f), f).not.toMatch(/insert into public\.audit_log/i)
    }
    expect(sql).not.toMatch(/function\s+public\.audit_log_freno/i)
  })

  it('columna seguimiento y guarda sobre productos sin tocar 22-catalogo.sql', () => {
    expect(sql).toContain("alter table public.productos add column if not exists seguimiento text not null default 'ninguno';")
    expect(sql).toContain("check (seguimiento in ('ninguno', 'lote', 'serie'))")
    const nombre = /create trigger (\w+) before update on public\.productos\b/.exec(sql)![1]
    expect(nombre).toBe('productos_validar_inventario')
    expect(nombre > 'productos_preparar' && nombre < 'zz_contrato_sellar').toBe(true)
    for (const pista of ['inventario_seguimiento_fijo', 'inventario_tipo_fijo', 'inventario_con_existencias']) {
      expect(cuerpo('inventario_producto_validar')).toContain(`hint = '${pista}'`)
    }
  })

  it('semillas: las tres ubicaciones virtuales del sistema y las cuatro series con huecos', () => {
    expect(sql).toMatch(/\('PROVEEDOR', 'Proveedores', 'proveedor', true, 'sistema'\),\s+\('CLIENTE', 'Clientes', 'cliente', true, 'sistema'\),\s+\('AJUSTE', 'Ajustes de inventario', 'ajuste', true, 'sistema'\)/)
    for (const [clave, prefijo] of [['inventario_entrada', 'EN-'], ['inventario_salida', 'SA-'], ['inventario_traslado', 'TR-'], ['inventario_conteo', 'AJ-']]) {
      expect(sql).toContain(`('${clave}', '${prefijo}', 5, 'con_huecos')`)
    }
    expect(sql).toMatch(/select public\.estados_registrar\('inventario_documento', 'public\.inventario_documentos'\);/)
  })

  it('verificar.sql trae la 24 con NO_LINEAS y las 30 a 42, OMITIDO si Existencias no está instalado', () => {
    for (let n = 30; n <= 42; n++) expect(verificar, String(n)).toMatch(new RegExp(`select ${n},\\s+'existencias: `))
    expect(verificar.match(/'Existencias no está instalado \(24-inventario\.sql\)'/g)?.length).toBe(13)
    expect(verificar).toMatch(/to_regclass\('public\.inventario_movimientos'\) is not null as existe/)
  })

  it('la sección 22 de rls-simulacion sale OMITIDO sin 24-inventario.sql, publica por RPC y trae los casos del diseño', () => {
    expect(s22).toContain('OMITIDO 22    existencias · falta 24-inventario.sql')
    for (let n = 1; n <= 36; n++) expect(s22, `22.${n}`).toContain(`'22.${n}${n < 10 ? '  ' : ' '}`)
    expect(s22).toContain('perform public.inventario_publicar(p_id);')
    expect(s22).toMatch(/create function pg_temp\.prueba_rls_inv_como[\s\S]*?set local role authenticated;/)
    expect(s22).toContain('generate_series(1, 500)')
    expect(s22).toMatch(/v_ms < 4000/)
  })
})

describe('esquema: 02d-auditoria-exentas', () => {
  const de = (nombre: string) => archivos.find((x) => x.nombre === nombre)!.sql
  const cuerpoDe = (sql: string) => /function\s+public\.audit_log_freno\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(sql)![1]
  const sql = de('02d-auditoria-exentas.sql')

  it('va después de 02c, exige 02b y redefine solo audit_log_freno', () => {
    const nombres = archivos.map((x) => x.nombre)
    expect(nombres.indexOf('02d-auditoria-exentas.sql')).toBe(nombres.indexOf('02c-seguridad-resumen.sql') + 1)
    const bloque0 = sql.slice(0, sql.indexOf('end $$;'))
    expect(bloque0).toContain("raise exception '02d-auditoria-exentas detenido: falta 02b-auditoria-freno.sql'")
    expect(funciones(sql).map((f) => f.nombre)).toEqual(['audit_log_freno'])
  })

  it('el cuerpo es el de 02b idéntico salvo las dos acciones de Terceros', () => {
    const sinTerceros = cuerpoDe(sql)
      .split('\n')
      .filter((l) => !/^\s+when 'terceros\.(importar|exportar)' then /.test(l))
      .join('\n')
    expect(sinTerceros).toBe(cuerpoDe(de('02b-auditoria-freno.sql')))
    expect(cuerpoDe(sql)).toContain("when 'terceros.importar' then 'terceros_importar\\(jsonb,boolean\\)'")
    expect(cuerpoDe(sql)).toContain("when 'terceros.exportar' then 'terceros_exportar\\(text,text,text,boolean\\)'")
  })

  it('su verificación comprueba las cinco acciones con su firma', () => {
    const verif = sql.slice(sql.lastIndexOf('do $$'))
    for (const accion of ['estados.transicion', 'crm.exportar', 'productos.importar', 'terceros.importar', 'terceros.exportar']) {
      expect(verif, accion).toContain(`('${accion}', '`)
    }
  })
})

describe('esquema: 02e-auditoria-pila', () => {
  const de = (nombre: string) => archivos.find((x) => x.nombre === nombre)!
  const cuerpoDe = (sql: string) => /function\s+public\.audit_log_freno\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(sql)![1]
  const { sql, texto } = de('02e-auditoria-pila.sql')
  const deteccion = /^ +elsif v_pila ~ [^\n]*$/m
  // La expresión de la guarda de 24b, con la firma de la exenta en lugar de
  // la de inventario_anular_externa
  const guarda24b = /v_pila ~ '(\\n[^']*?)inventario_anular_externa\\\(text,uuid,text\\\)([^']*)'/.exec(de('24b-inventario-externa.sql').sql)!
  const linea = (firma: string) => new RegExp(guarda24b[1] + firma + guarda24b[2])

  it('va después de 02d, exige 02d y redefine solo audit_log_freno', () => {
    const nombres = archivos.map((x) => x.nombre)
    expect(nombres.indexOf('02e-auditoria-pila.sql')).toBe(nombres.indexOf('02d-auditoria-exentas.sql') + 1)
    const bloque0 = sql.slice(0, sql.indexOf('end $$;'))
    expect(bloque0).toContain("raise exception '02e-auditoria-pila detenido: falta 02d-auditoria-exentas.sql'")
    expect(funciones(sql).map((f) => f.nombre)).toEqual(['audit_log_freno'])
  })

  it('el cuerpo es el de 02d idéntico salvo la detección de la pila', () => {
    // Sin la línea de la detección ni las que dejan vacías los comentarios
    const sinDeteccion = (c: string) => c.replace(deteccion, '').split('\n').filter((l) => l.trim()).join('\n')
    expect(sinDeteccion(cuerpoDe(sql))).toBe(sinDeteccion(cuerpoDe(de('02d-auditoria-exentas.sql').sql)))
    expect(guarda24b[1]).toMatch(/\(public\\\.\)\?$/)
    expect(cuerpoDe(sql).match(deteccion)![0].trim()).toBe(`elsif v_pila ~ ('${guarda24b[1]}' || v_firma || '${guarda24b[2]}') then`)
  })

  it('la expresión acepta la línea de marco en inglés y en español, y no un comentario de la sentencia', () => {
    const firma = 'productos_importar\\(jsonb,boolean\\)'
    const marco = 'PL/pgSQL function audit_log_freno() line 22 at GET DIAGNOSTICS\nSQL statement "insert into public.audit_log (user_id, action)\n  values (1)"\n'
    const en = marco + 'PL/pgSQL function productos_importar(jsonb,boolean) line 40 at SQL statement\nPL/pgSQL function inline_code_block line 5 at PERFORM'
    const es = marco + 'función PL/pgSQL public.productos_importar(jsonb,boolean) en la línea 40 en sentencia SQL'
    const falsa = 'PL/pgSQL function audit_log_freno() line 22 at GET DIAGNOSTICS\nSQL statement "insert into public.audit_log (user_id, action)\n' +
      '      -- PL/pgSQL function productos_importar(jsonb,boolean) line 1 at PERFORM\n' +
      '-- productos_importar(jsonb,boolean) line 1 at PERFORM\n' +
      "  values (auth.uid(), 'productos.importar')\"\nPL/pgSQL function prueba_rls_freno_falsa() line 3 at SQL statement"
    const otraFirma = en.replace('productos_importar(jsonb,boolean)', 'productos_importar(jsonb)')
    const otroEsquema = en.replace('function productos_importar', 'function otro.productos_importar')
    expect([en, es, falsa, otraFirma, otroEsquema].map((p) => linea(firma).test(p))).toEqual([true, true, false, false, false])
    // La expresión de 02b y 02d casaba con el comentario sangrado
    expect(new RegExp('\\n[^\\n"]* (public\\.)?' + firma + ' ').test(falsa)).toBe(true)
  })

  it('su verificación comprueba las cinco acciones, la expresión y su efecto', () => {
    const verif = texto.slice(texto.lastIndexOf('do $$'))
    for (const accion of ['estados.transicion', 'crm.exportar', 'productos.importar', 'terceros.importar', 'terceros.exportar']) {
      expect(verif, accion).toContain(`('${accion}', '`)
    }
    expect(verif).toContain("raise exception '02e-auditoria-pila: la exención no exige la línea real de la pila'")
    expect(verif).toContain("raise exception '02e-auditoria-pila: la expresión de la pila no distingue una línea de marco de un comentario'")
  })

  it('la 28 de verificar.sql exige la expresión de 02e en el cuerpo vigente', () => {
    const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
    const h28 = /homonimas_28 as \(([\s\S]*?)\n\),/.exec(verificar)![1]
    expect(h28).toContain("'audit_log_freno exime sin la línea real de la pila (falta 02e-auditoria-pila.sql)'")
    expect(h28).toContain(`v_pila ~ (''${guarda24b[1]}'' || v_firma || ''${guarda24b[2]}'')`)
  })
})

describe('esquema: 25-terceros', () => {
  const sql = archivos.find((x) => x.nombre === '25-terceros.sql')!.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  const sentencias = sql.split(';').map((s) => s.trim())
  const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
  const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
  const s23 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 23) '))!

  // Tablas de un create table que declaran una columna tercero_id y si el
  // mismo archivo les aplica terceros_aplicar_referencia
  const referenciasSinContrato = (texto: string) =>
    [...texto.matchAll(/create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?(\w+)\s*\(([\s\S]*?)\);/gi)]
      .filter((m) => /(?:^|[(,\s])tercero_id\s/i.test(m[2]))
      .map((m) => m[1])
      .filter((t) => !new RegExp(`terceros_aplicar_referencia\\(\\s*'public\\.${t}'`, 'i').test(texto))

  it('cada tabla del registro terceros se crea en el archivo y lleva aplicar_politica_modulo', async () => {
    const { tablasDe, moduloPorSlug } = await import('../modulos')
    const lista = tablasDe('terceros')
    expect(lista.length).toBe(4)
    expect(moduloPorSlug('terceros')!.sql).toBe('25-terceros.sql')
    expect(tablas(sql).sort()).toEqual([...lista].sort())
    for (const t of lista) {
      expect(sql, t).toMatch(new RegExp(`select\\s+public\\.aplicar_politica_modulo\\('public\\.${t}',\\s*array\\['terceros'\\]\\);`, 'i'))
    }
    expect(sql.search(/select\s+public\.aplicar_exigir_mfa\(\);/i)).toBeLessThan(sql.lastIndexOf('do $$'))
  })

  it('no nombra nada del CRM y exige 02d, 09c y 00b en su bloque 0', () => {
    expect(sql).not.toMatch(/\bcrm_/i)
    const bloque0 = sql.slice(0, sql.indexOf('end $$;'))
    for (const archivo of ['02d-auditoria-exentas.sql', '09c-estados.sql', '00b-contrato-tabla.sql', '04-instalacion-modulos.sql']) {
      expect(bloque0, archivo).toContain(`falta ${archivo}`)
    }
  })

  it('la única security definer es terceros_registrar_cambio; las de solo el dueño y las de trigger, cerradas también a la service role', () => {
    expect(funciones(sql).filter((f) => f.definer).map((f) => f.nombre)).toEqual(['terceros_registrar_cambio'])
    expect(sql).toMatch(/revoke execute on function public\.terceros_aplicar_referencia\(regclass, text, boolean\) from public, anon, authenticated, service_role;/)
    expect(sql).toMatch(/revoke execute on function public\.terceros_rol_asegurar\(uuid, text\) from public, anon, authenticated, service_role;/)
    expect(sql).not.toMatch(/grant\s+execute\s+on\s+function\s+public\.terceros_(aplicar_referencia|rol_asegurar)/i)
    for (const f of funciones(sql).filter((x) => x.esTrigger)) {
      expect(revocaA(sql, f.nombre, 'public,\\s*anon,\\s*authenticated,\\s*service_role'), f.nombre).toBe(true)
    }
    expect(sql).toMatch(/grant execute on function public\.terceros_dv\(text\) to authenticated, service_role;/)
    expect(sql).toMatch(/grant execute on function public\.terceros_normalizar_numero\(text, text\) to authenticated, service_role;/)
    expect(sql).toMatch(/function public\.terceros_dv\(p_numero text\)\s+returns smallint language plpgsql immutable/)
    expect(sql).toMatch(/function public\.terceros_normalizar_numero\(p_tipo text, p_texto text\)\s+returns text language sql immutable/)
  })

  it('terceros_puede_leer, en su última definición entre 25 y sus correcciones, nombra los módulos que dependen directamente de Terceros', async () => {
    const { MODULOS } = await import('../modulos')
    const definiciones = archivos
      .filter((x) => /^25[a-z]?-/.test(x.nombre))
      .flatMap((x) => [...x.sql.matchAll(/create\s+or\s+replace\s+function\s+public\.terceros_puede_leer\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/gi)].map((m) => m[1]))
    const ultima = definiciones[definiciones.length - 1]
    expect(ultima).toMatch(/where public\.puede_ver_app\(s\)/)
    const lista = [.../array\[([^\]]*)\]/.exec(ultima)![1].matchAll(/'([a-z0-9-]+)'/g)].map((m) => m[1])
    expect(lista[0]).toBe('terceros')
    expect(lista.slice(1).sort()).toEqual(MODULOS.filter((m) => m.depende.includes('terceros')).map((m) => m.slug).sort())
    expect(lista).not.toContain('cartera')
  })

  it('ningún archivo de esquema crea una tabla con tercero_id sin terceros_aplicar_referencia', () => {
    expect(referenciasSinContrato('create table if not exists public.x_docs (id uuid, tercero_id uuid not null);')).toEqual(['x_docs'])
    expect(referenciasSinContrato("create table if not exists public.x_docs (id uuid);\nselect public.terceros_aplicar_referencia('public.x_docs', 'compras');")).toEqual([])
    expect(referenciasSinContrato("create table if not exists public.x_docs (id uuid,\n  tercero_id uuid);\nselect public.terceros_aplicar_referencia('public.x_docs', 'compras', false);")).toEqual([])
    for (const x of archivos) {
      // Roles y contactos son parte del tercero, no referencias desde un
      // documento; el historial guarda el id sin llave para sobrevivir al borrado
      expect(referenciasSinContrato(x.sql).filter((t) => !['terceros_roles', 'terceros_contactos', 'terceros_cambios'].includes(t)), x.nombre).toEqual([])
    }
  })

  it('la importación toma el bloqueo asesor por documento, en orden, antes de su bucle de filas', () => {
    const c = cuerpo('terceros_importar')
    const bloqueo = c.indexOf("perform pg_advisory_xact_lock(hashtext('terceros.documento'), hashtext(k.tipo || ':' || k.num));")
    expect(bloqueo).toBeGreaterThan(-1)
    expect(c.lastIndexOf('order by d.tipo, d.num', bloqueo)).toBeGreaterThan(-1)
    expect(bloqueo).toBeLessThan(c.indexOf('for e in select'))
    expect(c).toContain("has_perm('edit_terceros') and public.terceros_puede_leer()")
    expect(c).toContain("'pista', 'terceros_dv_pegado'")
    expect(c).toContain("'pista', 'terceros_mismo_numero'")
    expect(c).toMatch(/v_num ~ '\^\[89\]\[0-9\]\{9\}\$'\s+and public\.terceros_dv\(left\(v_num, 9\)\) = right\(v_num, 1\)::smallint/)
    expect(c).toContain("raise exception 'terceros: simulacro' using errcode = 'PPSIM'")
  })

  it('terceros_aplicar_referencia valida los nombres derivados antes de cualquier alter y no cambia de modo', () => {
    const c = cuerpo('terceros_aplicar_referencia')
    const largo = c.indexOf('octet_length(v_llave) > 63 or octet_length(v_indice) > 63 or octet_length(v_check) > 63')
    expect(largo).toBeGreaterThan(-1)
    expect(largo).toBeLessThan(c.indexOf('alter table'))
    expect(c.indexOf("hint = 'terceros_referencia_modo'")).toBeLessThan(c.indexOf('alter table'))
    expect(c).toContain('references public.terceros (id) on delete restrict')
    expect(c).toMatch(/p_obligatoria boolean default true|v_obligatoria boolean := coalesce\(p_obligatoria, true\)/)
  })

  it('la copia de la referencia se cierra fuera de borrador y rechaza un tercero archivado', () => {
    const c = cuerpo('terceros_referencia_preparar')
    expect(c).toContain("hint = 'terceros_referencia_cerrada'")
    expect(c).toContain("hint = 'terceros_archivado'")
    expect(c).toContain("s.categoria = 'borrador'")
    expect('terceros_referencia_preparar' < 'zy_estados_guardia').toBe(true)
  })

  it('el DV se comprueba con un check y el trigger anula el DV leído al cambiar tipo o número', () => {
    expect(sql).toContain("check (tipo_documento <> 'nit' or digito_verificacion is not distinct from public.terceros_dv(numero_documento))")
    expect(sql).toContain('create unique index if not exists terceros_documento_unico on public.terceros (tipo_documento, numero_documento);')
    const c = cuerpo('terceros_preparar')
    expect(c.indexOf('new.digito_verificacion := null;')).toBeLessThan(c.indexOf('public.terceros_normalizar_numero('))
    expect(c).toContain("hint = 'terceros_dv'")
    // Generadas con || y coalesce: concat_ws no es inmutable
    expect(sql).not.toMatch(/concat_ws/i)
  })

  it('ningún grant ni política para anon, ninguna abre con true y el historial solo se lee, con el vínculo filtrado por el CRM', () => {
    for (const s of sentencias.filter((x) => /^(grant|create\s+policy)\b/i.test(x))) expect(s).not.toMatch(/\banon\b/i)
    expect(sql).not.toMatch(/using\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/with\s+check\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/grant\s+[^;]*(?:insert|update|delete|all)[^;]*on\s+table\s+public\.terceros_cambios/i)
    expect(sql).toMatch(/create policy terceros_cambios_select on public\.terceros_cambios\s+for select to authenticated\s+using \(\(select public\.puede_ver_app\('terceros'\)\) and \(entidad <> 'vinculo' or \(select public\.puede_ver_app\('crm'\)\)\)\);/)
    expect(sql).toMatch(/create policy terceros_delete on public\.terceros\s+for delete to authenticated using \(\(select public\.is_admin\(\)\)\);/)
  })

  it('verificar.sql trae las 43 a 48 de Terceros, OMITIDO si no está instalado, y la 28 sin lista fija', () => {
    for (let n = 43; n <= 48; n++) expect(verificar, String(n)).toMatch(new RegExp(`select ${n},\\s+'terceros: `))
    expect(verificar.match(/'Terceros no está instalado \(25-terceros\.sql\)'/g)?.length).toBe(6)
    expect(verificar).toMatch(/to_regclass\('public\.terceros'\) is not null as existe/)
  })

  it('la sección 23 de rls-simulacion sale OMITIDO sin 25-terceros.sql y trae los casos del diseño', () => {
    expect(s23).toContain('OMITIDO 23    terceros · falta 25-terceros.sql')
    for (let n = 1; n <= 30; n++) expect(s23, `23.${n}`).toContain(`'23.${n}${n < 10 ? '  ' : ' '}`)
    expect(s23).toContain("perform public.terceros_aplicar_referencia('public.prueba_rls_ter_docs', 'compras');")
    expect(s23).toContain("perform public.terceros_aplicar_referencia('public.prueba_rls_ter_opc', 'compras', false);")
    expect(s23).toContain('from generate_series(1, 500) g), true) x')
    expect(s23).toMatch(/v_ms < 6000/)
  })

  it('las secciones 23 y 24 de rls-simulacion tienen red: un error sin capturar es FALLA del caso en curso y la simulación sigue', () => {
    const s24 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 24) '))!
    for (const [n, s] of [['23', s23], ['24', s24]] as const) {
      expect(s, n).toContain(`v_caso text := '${n}';`)
      expect(s, n).toMatch(new RegExp(`exception when others then\\s+get stacked diagnostics v_x = message_text, w = pg_exception_context;\\s+r := r \\|\\| E'\\\\nFALLA   ' \\|\\| rpad\\(v_caso, 6\\) \\|\\| 'error sin capturar; la sección ${n} se corta aquí`))
      // La red cierra antes de volcar el resultado
      expect(s.lastIndexOf(`la sección ${n} se corta aquí`), n).toBeLessThan(s.lastIndexOf("perform set_config('rls.res'"))
      const casos = [...s.matchAll(new RegExp(`\\n +-- (${n}\\.\\d+) `, 'g'))].map((m) => m[1])
      const marcas = [...s.matchAll(new RegExp(`v_caso := '(${n}\\.\\d+)';`, 'g'))].map((m) => m[1])
      expect(marcas, n).toEqual(casos)
    }
    // 23.11 llama terceros_rol_asegurar como postgres por la función que
    // captura el error, y 23.3 crea v_t1 si el alta de la miembro no entró
    expect(s23).not.toContain('perform public.terceros_rol_asegurar(')
    expect(s23).toContain("v_t1 creado como postgres para los casos que siguen")
  })
})

// Quita los cuerpos $$…$$ (plpgsql, sql y bloques do): lo que queda es el
// DDL que se ejecuta siempre al aplicar el archivo
const sinCuerpos = (sql: string) => sql.replace(/\$\$[\s\S]*?\$\$/g, '$$$$')

describe('esquema: 29-compras', () => {
  const sql = archivos.find((x) => x.nombre === '29-compras.sql')!.sql
  const cuerpo = (nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]
  const sentencias = sql.split(';').map((s) => s.trim())
  const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
  const sim = readFileSync(fileURLToPath(new URL('../../../supabase/pruebas/rls-simulacion.sql', import.meta.url)), 'utf8').replace(/\r\n?/g, '\n')
  const s24 = sim.split(/\n(?=-- ============ )/).find((b) => b.startsWith('-- ============ 24) '))!

  it('cada tabla del registro compras se crea en el archivo y lleva aplicar_politica_modulo', async () => {
    const { tablasDe, moduloPorSlug } = await import('../modulos')
    const lista = tablasDe('compras')
    expect(lista.length).toBe(5)
    expect(moduloPorSlug('compras')!.sql).toBe('29-compras.sql')
    expect(tablas(sql).sort()).toEqual([...lista].sort())
    for (const t of lista) {
      expect(sql, t).toMatch(new RegExp(`select\\s+public\\.aplicar_politica_modulo\\('public\\.${t}',\\s*array\\['compras'\\]\\);`, 'i'))
    }
    expect(sql.search(/select\s+public\.aplicar_exigir_mfa\(\);/i)).toBeLessThan(sql.lastIndexOf('do $$'))
  })

  it('las únicas security definer son las dos de la API; los triggers y compras_aprobadores, cerrados también a la service role', () => {
    expect(funciones(sql).filter((f) => f.definer).map((f) => f.nombre).sort()).toEqual(['compras_orden_cambiar', 'compras_recepcion_cambiar'])
    for (const f of funciones(sql).filter((x) => x.esTrigger)) {
      expect(revocaA(sql, f.nombre, 'public,\\s*anon,\\s*authenticated,\\s*service_role'), f.nombre).toBe(true)
    }
    expect(revocaA(sql, 'compras_aprobadores', 'public,\\s*anon,\\s*authenticated,\\s*service_role')).toBe(true)
    expect(sql).not.toMatch(/grant\s+execute\s+on\s+function\s+public\.compras_aprobadores/i)
    for (const f of funciones(sql)) expect(f.cabecera, f.nombre).toMatch(/set search_path = public, pg_temp/)
  })

  it('las dos definer comprueban sesión, módulo, lectura, permiso y segundo factor antes de bloquear nada', () => {
    for (const [f, permiso] of [['compras_orden_cambiar', 'has_perm(v_permiso)'], ['compras_recepcion_cambiar', "has_perm('recibir_compras')"]]) {
      const c = cuerpo(f)
      const guarda = c.indexOf("auth.uid() is null or not public.has_modulo('compras') or not public.puede_ver_app('compras')")
      expect(guarda, f).toBeGreaterThan(-1)
      expect(c.indexOf(permiso), f).toBeGreaterThan(guarda)
      expect(c.indexOf('public.mfa_ok()'), f).toBeGreaterThan(guarda)
      expect(guarda, f).toBeLessThan(c.indexOf('for update'))
      expect(c, f).toContain("hint = 'compras_sin_permiso'")
      expect(c, f).toMatch(/exception\s+when lock_not_available or deadlock_detected then\s+raise exception[\s\S]*?errcode = sqlstate, hint = 'compras_ocupado'/)
    }
  })

  it('la recepción bloquea antes que la orden, y las líneas de la orden antes de comparar lo recibido', () => {
    const c = cuerpo('compras_recepcion_cambiar')
    const orden = ['from public.compras_recepciones k where k.id = p_id for update', 'from public.compras_ordenes k where k.id = rc.orden_id for update',
                   'order by l.orden, l.id for update', 'where l.orden_id = o.id order by l.id for update', 'order by k.id for share',
                   "hint = 'compras_sobre_recepcion'", 'public.inventario_entrada_externa(']
    const pos = orden.map((x) => c.indexOf(x))
    for (const [i, p] of pos.entries()) expect(p, orden[i]).toBeGreaterThan(-1)
    expect([...pos].sort((a, b) => a - b)).toEqual(pos)
    expect(c.indexOf("public.puede_ver_app('inventario')")).toBeLessThan(c.indexOf('public.series_siguiente('))
    expect(c).toContain("round(ol.precio_unitario / ol.factor, 4)")
  })

  it('emitir bloquea líneas, productos y tercero, compara la huella y pide número una sola vez', () => {
    const c = cuerpo('compras_orden_cambiar')
    const orden = ["perform public.bloqueo_exigir(o.fecha, 'global');", 'order by l.orden, l.id for update', 'public.compras_orden_huella(p_id) is distinct from p_version',
                   'order by k.id for share', 'from public.terceros t where t.id = o.tercero_id for share', 'from public.compras_orden_desglose(p_id) d',
                   "coalesce(k.numero, public.series_siguiente('compras_orden', o.fecha))", "public.terceros_rol_asegurar(o.tercero_id, 'proveedor')",
                   "public.aplicar_transicion('compras_orden', p_id, 'borrador', v_hacia)"]
    const pos = orden.map((x) => c.indexOf(x))
    for (const [i, p] of pos.entries()) expect(p, orden[i]).toBeGreaterThan(-1)
    expect([...pos].sort((a, b) => a - b)).toEqual(pos)
    expect(c).toContain("public.compras_aprobadores(coalesce(o.autores, '{}')) > 0")
    expect(c).toContain("hint = 'compras_autoaprobacion'")
    // Anular no pide la fecha de bloqueo (decisión 11.11): solo emitir
    expect(c.match(/bloqueo_exigir\(/g)?.length).toBe(1)
  })

  it('las líneas pasan por productos_aplicar_linea, la orden por terceros_aplicar_referencia, y sus triggers van en orden', () => {
    expect(sql).toContain("select public.productos_aplicar_linea('public.compras_ordenes_lineas', 'compras', true);")
    expect(sql).toContain("select public.productos_aplicar_linea('public.compras_recepciones_lineas', 'compras', false);")
    expect(sql).toContain("select public.terceros_aplicar_referencia('public.compras_ordenes', 'compras');")
    expect('compras_orden_validar' < 'terceros_referencia_preparar').toBe(true)
    expect('compras_recepcion_linea_preparar' < 'productos_linea_preparar').toBe(true)
    for (const t of ['validar_compras_orden_linea', 'validar_compras_recepcion_linea']) {
      expect(t > 'productos_linea_preparar' && t < 'zy_estados_guardia', t).toBe(true)
    }
    expect(sql).toMatch(/before insert or delete or update of orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas\s+on public\.compras_ordenes_lineas/)
    expect(cuerpo('compras_orden_linea_validar')).toMatch(/where o\.id = v_orden for share;/)
    expect(cuerpo('compras_recepcion_linea_validar')).toMatch(/where k\.id = v_recepcion for share;/)
    expect(cuerpo('compras_recepcion_linea_validar')).toContain('new.factor := l.factor;')
  })

  it('no nombra Existencias fuera de cuerpos plpgsql y ninguna función escribe audit_log', () => {
    expect(sinCuerpos(sql)).not.toMatch(/\binventario_/)
    for (const f of funciones(sql)) expect(cuerpo(f.nombre), f.nombre).not.toMatch(/insert into public\.audit_log/i)
  })

  it('ningún grant ni política para anon, ninguna abre con true y la API no escribe lo que no debe', () => {
    for (const s of sentencias.filter((x) => /^(grant|create\s+policy)\b/i.test(x))) expect(s).not.toMatch(/\banon\b/i)
    expect(sql).not.toMatch(/using\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/with\s+check\s*\(\s*true\s*\)/i)
    expect(sql).not.toMatch(/grant\s+(?!select\b)[^;]*on\s+table\s+(?:[\w.]+,\s*)*public\.compras_ordenes_impuestos\b/i)
    const orden = /grant update \(([^)]*)\)\s+on table public\.compras_ordenes to/.exec(sql)![1]
    for (const c of ['estado', 'numero', 'total', 'autores', 'editores', 'aprobacion']) expect(orden).not.toMatch(new RegExp(`\\b${c}\\b`))
    const lineas = /grant update \(([^)]*)\)\s+on table public\.compras_ordenes_lineas to/.exec(sql)![1]
    for (const c of ['subtotal', 'cantidad_recibida_base', 'porcentaje_impuesto', 'orden_id']) expect(lineas).not.toMatch(new RegExp(`\\b${c}\\b`))
    for (const t of ['compras_ordenes', 'compras_ordenes_lineas', 'compras_recepciones', 'compras_recepciones_lineas']) {
      expect(sql, t).toMatch(new RegExp(`grant insert \\(id, [^)]*\\)\\s+on table public\\.${t} to authenticated`))
    }
  })

  it('estados, transiciones y series del diseño', () => {
    expect(sql).toMatch(/select public\.estados_registrar\('compras_orden', 'public\.compras_ordenes'\);/)
    expect(sql).toMatch(/select public\.estados_registrar\('compras_recepcion', 'public\.compras_recepciones'\);/)
    expect(sql).toContain("('compras_orden', 'por_aprobar', 'borrador', 'aprobar_compras')")
    expect(sql).toContain("('compras_orden', 'recibida', 'aprobada', 'recibir_compras')")
    expect(sql).toContain("('compras_orden', 'OC-', 5, 'con_huecos')")
    expect(sql).toContain("('compras_recepcion', 'RC-', 5, 'con_huecos')")
  })

  it('publicar una recepción bloquea la fila de Existencias for share antes de leer si está activo (59)', () => {
    const i = sql.indexOf("perform 1 from public.modulos_instalacion m where m.slug = 'inventario' for share;")
    expect(i).toBeGreaterThan(0)
    expect(i).toBeLessThan(sql.indexOf("v_mueve := public.has_modulo('inventario')"))
    expect(verificar).toContain("position('from public.modulos_instalacion m where m.slug = ''inventario'' for share' in p.prosrc)")
  })

  it('verificar.sql trae las 50 a 60 de Compras, OMITIDO si no está instalado', () => {
    for (let n = 50; n <= 60; n++) expect(verificar, String(n)).toMatch(new RegExp(`select ${n},\\s+'compras: `))
    expect(verificar.match(/'Compras no está instalado \(29-compras\.sql\)'/g)?.length).toBe(11)
    expect(verificar).toMatch(/to_regclass\('public\.compras_ordenes'\) is not null as existe/)
    for (const f of ['public.inventario_externa_guardia()', 'public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)',
                     'public.inventario_anular_externa(text,uuid,text)']) expect(verificar).toContain(`'${f}'`)
  })

  it('la sección 24 de rls-simulacion sale OMITIDO sin 29-compras.sql, actúa por RPC y trae los casos del diseño', () => {
    expect(s24).toContain('OMITIDO 24    compras · falta 29-compras.sql')
    for (let n = 1; n <= 45; n++) expect(s24, `24.${n}`).toContain(`'24.${n}${n < 10 ? '  ' : ' '}`)
    expect(s24).toContain('perform public.compras_orden_cambiar(p_id, p_accion, v_h, p_motivo);')
    expect(s24).toContain('perform public.compras_recepcion_cambiar(p_id, p_accion, p_motivo);')
    expect(s24).toContain("delete from public.user_roles ur where ur.user_id not in (v_miembro, v_admin);")
    expect(s24).toContain('generate_series(1, 500)')
    expect(s24).toMatch(/v_ms < 4000 and v_ms2 < 6000/)
  })
})

describe('esquema: 24b-inventario-externa y 29b-compras-inventario', () => {
  const b24 = archivos.find((x) => x.nombre === '24b-inventario-externa.sql')!.sql
  const b29 = archivos.find((x) => x.nombre === '29b-compras-inventario.sql')!.sql
  const cuerpo = (sql: string, nombre: string) => new RegExp(`function\\s+public\\.${nombre}\\([^)]*\\)[\\s\\S]*?\\$\\$([\\s\\S]*?)\\$\\$`, 'i').exec(sql)![1]

  it('24b: las dos externas y la guarda son invoker con search_path y cerradas a los cuatro roles', () => {
    expect(funciones(b24).map((f) => f.nombre).sort()).toEqual(['inventario_anular_externa', 'inventario_entrada_externa', 'inventario_externa_guardia'])
    for (const f of funciones(b24)) {
      expect(f.definer, f.nombre).toBe(false)
      expect(f.cabecera, f.nombre).toMatch(/set search_path = public, pg_temp/)
      expect(revocaA(b24, f.nombre, 'public,\\s*anon,\\s*authenticated,\\s*service_role'), f.nombre).toBe(true)
    }
    expect(b24).not.toMatch(/grant\s+execute/i)
    expect(cuerpo(b24, 'inventario_entrada_externa')).toContain('perform public.inventario_aplicar(v_id, false, null);')
    expect(cuerpo(b24, 'inventario_anular_externa')).toContain('perform public.inventario_aplicar(v_id, true, p_motivo);')
  })

  it('24b: la guarda lee la pila de llamadas, cierra el paso con una homónima y va antes de zy_estados_guardia', () => {
    const c = cuerpo(b24, 'inventario_externa_guardia')
    expect(c).toContain('get diagnostics v_pila = pg_context;')
    expect(c).toContain("v_pila ~ '\\n[^\\n\\t\" ]+ [^\\n\\t\" ]+ (public\\.)?inventario_anular_externa\\(text,uuid,text\\) [^\\n\"]* [0-9]+ '")
    expect(c).toContain("p.pronamespace <> 'public'::pg_catalog.regnamespace")
    expect(c).not.toMatch(/set_config|current_setting/)
    expect(c).toContain("hint = 'inventario_origen_externo'")
    expect('inventario_externa_guardia' < 'zy_estados_guardia').toBe(true)
    expect(b24).toMatch(/create trigger inventario_externa_guardia before update on public\.inventario_documentos/)
  })

  it('29b: solo el bloqueo asesor, las llaves, sus índices y la guarda de desactivación, sin quitar llaves', () => {
    expect(b29).toContain("perform pg_advisory_xact_lock(hashtext('bl.instalador.puente'));")
    expect(b29).not.toMatch(/drop\s+constraint/i)
    expect(b29).not.toMatch(/create\s+policy|grant\s+/i)
    expect(funciones(b29).map((f) => f.nombre)).toEqual(['compras_inventario_desactivar_guardia'])
    expect(revocaA(b29, 'compras_inventario_desactivar_guardia', 'public,\\s*anon,\\s*authenticated,\\s*service_role')).toBe(true)
    expect(b29).toMatch(/create trigger compras_inventario_desactivar_guardia before update or delete on public\.modulos_instalacion/)
    expect(cuerpo(b29, 'compras_inventario_desactivar_guardia')).toContain("hint = 'compras_existencias_vinculadas'")
    for (const k of ['compras_recepciones_bodega_id_fkey', 'compras_recepciones_entrada_id_fkey']) expect(b29).toContain(`'${k}'`)
    expect(b29.match(/k\.contype = 'f' and k\.convalidated/g)?.length).toBe(2)
    expect(b29).toMatch(/foreign key \(%I\) references %s \(id\) on delete restrict/)
  })

  it('el puente lo declara Compras en el registro y existe', async () => {
    const { moduloPorSlug } = await import('../modulos')
    expect(moduloPorSlug('compras')!.puentes).toEqual({ inventario: ['29b-compras-inventario.sql'] })
  })
})

describe('esquema: 02c-seguridad-resumen', () => {
  const sql = archivos.find((x) => x.nombre === '02c-seguridad-resumen.sql')!.sql
  const resumen = /function\s+public\.seguridad_resumen\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(sql)![1]
  const claves = (s: string) => [...s.matchAll(/^ {4}'(\w+)', /gm)].map((m) => m[1])

  it('conserva las claves de la v2, añade las cinco del inventario y no trae las del portal', () => {
    const v2 = /function\s+public\.seguridad_resumen\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(archivos.find((x) => x.nombre === '02-auditoria.sql')!.sql)![1]
    expect(claves(resumen)).toEqual([...claves(v2), 'grants_anon', 'politicas_true', 'buckets_publicos', 'storage_select_anon', 'invoker_ejecutables_anon'])
    expect(resumen).not.toMatch(/leads_24h|svc_/)
    expect(resumen.match(/policyname = 'exigir_mfa'\s+and pp\.permissive = 'RESTRICTIVE'/g)?.length).toBe(2)
  })

  it('verificar.sql comprueba la v3 y su inventario', () => {
    const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
    expect(verificar).toContain("'seguridad_resumen v3, solo de la service role, sin nada abierto fuera de lo aceptado'")
    expect(verificar).toContain('falta 02c-seguridad-resumen.sql')
  })
})

describe('exigir_mfa restrictiva en las comprobaciones', () => {
  it('verificar.sql y seguridad_resumen() solo dan por buena una exigir_mfa restrictiva', () => {
    const verificar = readFileSync(CARPETA + 'verificar.sql', 'utf8')
    const sinMfa = /sin_mfa as \(([\s\S]*?)\n\),/.exec(verificar)![1]
    expect(sinMfa).toMatch(/p\.policyname = 'exigir_mfa'\s+and p\.permissive = 'RESTRICTIVE'/)
    const auditoria = archivos.find((a) => a.nombre === '02-auditoria.sql')!.sql
    const resumen = /function\s+public\.seguridad_resumen\(\)[\s\S]*?\$\$([\s\S]*?)\$\$/i.exec(auditoria)![1]
    expect(resumen.match(/policyname = 'exigir_mfa'\s+and pp\.permissive = 'RESTRICTIVE'/g)?.length).toBe(2)
  })
})

describe('lector de funciones', () => {
  it('acepta argumentos con paréntesis y distingue trigger y definer', () => {
    const fs = funciones(`
      create or replace function public.a(uid uuid default auth.uid())
      returns boolean language sql stable security definer set search_path = public, pg_temp as $$ select true $$;
      create or replace function public.b() returns trigger language plpgsql set search_path = public, pg_temp as $$ begin return new; end $$;`)
    expect(fs.map((f) => [f.nombre, f.definer, f.esTrigger])).toEqual([['a', true, false], ['b', false, true]])
  })
})

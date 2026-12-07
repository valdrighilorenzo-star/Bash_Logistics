// Script de módulos con un cliente falso: dependencias, cascada, límites,
// el SQL del módulo una sola vez, sus correcciones con letra en orden y la
// cadena de conexión fuera de la salida.
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'
import {
  ACTIVAR_MODULO,
  CONSULTA_APLICADO,
  CONSULTA_BLOQUEO,
  CONSULTA_DESBLOQUEO,
  CONSULTA_FILAS,
  CONSULTA_HAY_TABLA,
  DESACTIVAR_MODULO,
  FUSIONAR_LIMITES,
  INSERT_MODULO,
  LIMITES_POR_DEFECTO,
  archivosDeModulo,
  leerArgumentos,
  main,
  puentesDe,
} from '../modulos.mjs'
import { MODULOS, moduloPorSlug } from '../../../src/lib/modulos.ts'

// Valores armados al correr: este archivo no lleva ninguno literal
const CLAVE = ['Qw7', 'zR!', '2Kp'].join('')
const CADENA = `postgresql://postgres.ref:${encodeURIComponent(CLAVE)}@aws-0.pooler.supabase.com:5432/postgres`
const ENV = { SUPABASE_DB_URL: CADENA }

let carpeta
beforeEach(() => {
  carpeta = mkdtempSync(join(tmpdir(), 'modulos-'))
  writeFileSync(join(carpeta, '11-chat.sql'), 'select 1;\n')
  writeFileSync(join(carpeta, '20-proyectos.sql'), 'select 1;\n')
})
afterEach(() => rmSync(carpeta, { recursive: true, force: true }))

const fila = (slug, activo = true, limites = {}) => ({ slug, activo, limites })

function clienteFalso({ filas = [fila('nucleo', true, { miembros: 10 })], aplicados = [], hayTabla = true, fallaEn = null, mensajeError = null, bloqueo = true } = {}) {
  const ejecutadas = []
  const consultar = async (texto, params) => {
    ejecutadas.push({ texto, params })
    if (fallaEn && texto === fallaEn) throw new Error(mensajeError ?? `error de sql con ${CADENA}`)
    if (texto === CONSULTA_HAY_TABLA) return [{ existe: hayTabla }]
    if (texto === CONSULTA_BLOQUEO) return [{ obtenido: bloqueo }]
    if (texto === CONSULTA_FILAS) return filas
    if (texto === CONSULTA_APLICADO) return aplicados.includes(params[0]) ? [{ aplicado: 1 }] : []
    return []
  }
  return {
    ejecutadas,
    consultar,
    transaccion: async (fn) => {
      ejecutadas.push({ texto: 'BEGIN' })
      await fn({ consultar })
      ejecutadas.push({ texto: 'COMMIT' })
    },
    cerrar: async () => ejecutadas.push({ texto: 'END' }),
  }
}

async function correr(argv, config = {}) {
  const cliente = clienteFalso(config)
  const salida = []
  const errores = []
  const aplicadas = []
  const codigo = await main(argv, {
    env: config.env ?? ENV,
    log: (s) => salida.push(String(s)),
    error: (s) => errores.push(String(s)),
    carpeta,
    crearCliente: async () => cliente,
    registro: config.registro,
    aplicarArchivo: async (ruta) => {
      aplicadas.push(ruta)
      return (config.fallan ?? []).some((n) => ruta.endsWith(n)) ? 1 : (config.codigoAplicar ?? 0)
    },
  })
  const escritas = (texto) => cliente.ejecutadas.filter((e) => e.texto === texto).map((e) => e.params)
  return { codigo, salida, errores, texto: [...salida, ...errores].join('\n'), cliente, aplicadas, escritas }
}

describe('modulos.mjs: opciones', () => {
  it('lee cada acción y rechaza combinaciones malas', () => {
    expect(leerArgumentos(['--listar'])).toMatchObject({ accion: 'listar' })
    expect(leerArgumentos(['--activar', 'ia', '--limites', '{"ia_dia_equipo": 50}'])).toMatchObject({ accion: 'activar', slug: 'ia', limites: { ia_dia_equipo: 50 } })
    expect(leerArgumentos(['--limites', 'nucleo', '{"miembros": 25}'])).toMatchObject({ accion: 'limites', slug: 'nucleo', limites: { miembros: 25 } })
    expect(leerArgumentos(['--desactivar', 'proyectos', '--cascada'])).toMatchObject({ accion: 'desactivar', cascada: true })
    expect(() => leerArgumentos([])).toThrow(/Falta la acción/)
    expect(() => leerArgumentos(['--listar', '--activar', 'ia'])).toThrow(/Una sola acción/)
    expect(() => leerArgumentos(['--activar', 'ia', '--cascada'])).toThrow(/--cascada/)
    expect(() => leerArgumentos(['--activar', 'ia', '--limites', '[1]'])).toThrow(/objeto JSON/)
    expect(() => leerArgumentos(['--activar'])).toThrow(/necesita un valor/)
  })

  it('una opción mala sale con 2 sin conectar', async () => {
    const r = await correr(['--borrar', 'chat'])
    expect(r.codigo).toBe(2)
    expect(r.cliente.ejecutadas).toEqual([])
  })
})

describe('modulos.mjs: activar', () => {
  it('con dependencias duras inactivas sale con 1 e informa el orden de activación, marcando los planeados', async () => {
    const r = await correr(['--activar', 'facturacion'])
    expect(r.codigo).toBe(1)
    expect(r.errores).toContain('AVISO orden de activación: productos, terceros, facturacion (planeado)')
    expect(r.escritas(INSERT_MODULO)).toEqual([])
    expect(r.escritas(ACTIVAR_MODULO)).toEqual([])
    // Las activas no figuran; inventario y compras (blandas) nunca
    const conTerceros = await correr(['--activar', 'facturacion'], { filas: [fila('nucleo'), fila('terceros')] })
    expect(conTerceros.errores).toContain('AVISO orden de activación: productos, facturacion (planeado)')
    expect(conTerceros.texto).not.toMatch(/inventario|compras/)
    // Sin dependencias que falten no hay orden que informar
    const sinDeps = await correr(['--activar', 'contabilidad'])
    expect(sinDeps.codigo).toBe(1)
    expect(sinDeps.texto).not.toMatch(/orden de activación/)
  })

  it('un módulo desconocido, planeado o sin esquema todavía no se activa', async () => {
    expect((await correr(['--activar', 'nada'])).codigo).toBe(1)
    const r = await correr(['--activar', 'ventas'], { filas: [fila('nucleo'), fila('productos'), fila('terceros')] })
    expect(r.codigo).toBe(1)
    expect(r.errores.join('\n')).toMatch(/planeado/)
    // Aunque su archivo apareciera en la carpeta: manda el registro (PP-DEC-21)
    const chat = await correr(['--activar', 'chat'])
    expect(chat.codigo).toBe(1)
    expect(chat.errores).toEqual(['DIFIERE módulo planeado, todavía sin fase: chat'])
    expect(chat.aplicadas).toEqual([])
    expect(chat.escritas(INSERT_MODULO)).toEqual([])
  })

  it('aplica el SQL del módulo una sola vez: si ya figura en esquema_aplicado no lo vuelve a aplicar', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    const primera = await correr(['--activar', 'crm'])
    expect(primera.codigo).toBe(0)
    expect(primera.aplicadas).toEqual([join(carpeta, '21-crm.sql')])
    expect(primera.escritas(CONSULTA_APLICADO)).toEqual([['21-crm.sql']])
    expect(primera.escritas(INSERT_MODULO)).toEqual([['crm', '{}']])

    const segunda = await correr(['--activar', 'crm'], { filas: [fila('nucleo'), fila('crm', false)], aplicados: ['21-crm.sql'] })
    expect(segunda.codigo).toBe(0)
    expect(segunda.aplicadas).toEqual([])
    expect(segunda.escritas(ACTIVAR_MODULO)).toEqual([['crm', '{}']])
  })

  it('aplica en orden el archivo del módulo y sus correcciones con letra, y solo las del mismo número', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    writeFileSync(join(carpeta, '21c-crm-otra.sql'), 'select 3;\n')
    writeFileSync(join(carpeta, '21b-crm-correccion.sql'), 'select 2;\n')
    writeFileSync(join(carpeta, '22-catalogo.sql'), 'select 1;\n')
    const r = await correr(['--activar', 'crm'])
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual(['21-crm.sql', '21b-crm-correccion.sql', '21c-crm-otra.sql'].map((n) => join(carpeta, n)))
    expect(r.escritas(INSERT_MODULO)).toEqual([['crm', '{}']])
    expect(r.salida).toContain('OK crm activo')
  })

  it('un módulo ya activo con su archivo aplicado y una corrección pendiente aplica solo la corrección', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    writeFileSync(join(carpeta, '21b-crm-correccion.sql'), 'select 2;\n')
    const config = { filas: [fila('nucleo'), fila('crm')], aplicados: ['21-crm.sql'] }
    const r = await correr(['--activar', 'crm'], config)
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual([join(carpeta, '21b-crm-correccion.sql')])
    expect(r.escritas(ACTIVAR_MODULO)).toEqual([['crm', '{}']])
    expect(r.escritas(INSERT_MODULO)).toEqual([])
    expect(r.salida).toContain('OK crm activo')

    const alDia = await correr(['--activar', 'crm'], { ...config, aplicados: ['21-crm.sql', '21b-crm-correccion.sql'] })
    expect(alDia.codigo).toBe(0)
    expect(alDia.aplicadas).toEqual([])
    expect(alDia.salida).toContain('OK crm activo')
  })

  it('si una corrección falla se detiene ahí: no aplica las siguientes y sale con 1', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    writeFileSync(join(carpeta, '21b-crm-correccion.sql'), 'select 2;\n')
    writeFileSync(join(carpeta, '21c-crm-otra.sql'), 'select 3;\n')
    const r = await correr(['--activar', 'crm'], { filas: [fila('nucleo'), fila('crm')], aplicados: ['21-crm.sql'], codigoAplicar: 1 })
    expect(r.codigo).toBe(1)
    expect(r.aplicadas).toEqual([join(carpeta, '21b-crm-correccion.sql')])
    expect(r.errores.join('\n')).toMatch(/no se aplicó 21b-crm-correccion\.sql: el módulo crm queda con esa corrección pendiente/)
    expect(r.escritas(ACTIVAR_MODULO)).toEqual([])
  })

  it('si el SQL del módulo falla, la fila no se escribe y sale con 1', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    const r = await correr(['--activar', 'crm'], { codigoAplicar: 1 })
    expect(r.codigo).toBe(1)
    expect(r.aplicadas).toEqual([join(carpeta, '21-crm.sql')])
    expect(r.escritas(INSERT_MODULO)).toEqual([])
  })

  it('sin el archivo del módulo en supabase/esquema sale con 2 sin escribir', async () => {
    const r = await correr(['--activar', 'crm'])
    expect(r.codigo).toBe(2)
    expect(r.errores[0]).toMatch(/21-crm\.sql/)
    expect(r.aplicadas).toEqual([])
    expect(r.escritas(INSERT_MODULO)).toEqual([])
  })

  it('un módulo nuevo sin --limites recibe los límites por defecto (PP-LIM); con --limites, los dados', async () => {
    const ia = await correr(['--activar', 'ia'])
    expect(ia.escritas(INSERT_MODULO)).toEqual([['ia', JSON.stringify(LIMITES_POR_DEFECTO.ia)]])
    expect(LIMITES_POR_DEFECTO.ia).toEqual({ ia_hora_miembro: 20, ia_dia_equipo: 300 })
    const dados = await correr(['--activar', 'ia', '--limites', '{"ia_dia_equipo": 50}'])
    expect(dados.escritas(INSERT_MODULO)).toEqual([['ia', '{"ia_dia_equipo":50}']])
  })

  it('los límites por defecto solo usan claves declaradas por cada módulo', () => {
    for (const [slug, limites] of Object.entries(LIMITES_POR_DEFECTO)) {
      const m = moduloPorSlug(slug)
      for (const clave of Object.keys(limites)) expect(m.limites, `${slug}.${clave}`).toHaveProperty(clave)
    }
  })

  it('sin modulos_instalacion (falta 04) sale con 2', async () => {
    const r = await correr(['--activar', 'ia'], { hayTabla: false })
    expect(r.codigo).toBe(2)
    expect(r.errores[0]).toMatch(/modulos_instalacion/)
  })
})

describe('modulos.mjs: desactivar', () => {
  const activos = [fila('nucleo'), fila('proyectos'), fila('disenos'), fila('gerencia')]

  it('con dependientes activos sale con 1 y no escribe', async () => {
    const r = await correr(['--desactivar', 'proyectos'], { filas: activos })
    expect(r.codigo).toBe(1)
    expect(r.errores.join('\n')).toMatch(/disenos depende de proyectos/)
    expect(r.escritas(DESACTIVAR_MODULO)).toEqual([])
  })

  it('con --cascada desactiva los dependientes primero y el propio al final, en una transacción', async () => {
    const r = await correr(['--desactivar', 'proyectos', '--cascada'], { filas: activos })
    expect(r.codigo).toBe(0)
    expect(r.escritas(DESACTIVAR_MODULO).map((p) => p[0])).toEqual(['disenos', 'gerencia', 'proyectos'])
    const textos = r.cliente.ejecutadas.map((e) => e.texto)
    expect(textos.indexOf('BEGIN')).toBeLessThan(textos.indexOf(DESACTIVAR_MODULO))
    expect(textos.lastIndexOf(DESACTIVAR_MODULO)).toBeLessThan(textos.indexOf('COMMIT'))
    expect(r.salida.join('\n')).toMatch(/AVISO .*un minuto/)
  })

  it('el núcleo no se desactiva', async () => {
    const r = await correr(['--desactivar', 'nucleo'])
    expect(r.codigo).toBe(1)
    expect(r.escritas(DESACTIVAR_MODULO)).toEqual([])
  })
})

describe('modulos.mjs: límites y listado', () => {
  it('una clave de límite desconocida sale con 1 sin conectar', async () => {
    const r = await correr(['--limites', 'nucleo', '{"cupo": 3}'])
    expect(r.codigo).toBe(1)
    expect(r.errores.join('\n')).toMatch(/cupo/)
    expect(r.cliente.ejecutadas).toEqual([])
    expect((await correr(['--limites', 'nucleo', '{"miembros": -1}'])).codigo).toBe(1)
    expect((await correr(['--activar', 'ia', '--limites', '{"miembros": 5}'])).codigo).toBe(1)
  })

  it('fusiona los límites de un módulo con fila; sin fila sale con 1', async () => {
    const r = await correr(['--limites', 'nucleo', '{"miembros": 25, "almacenamiento_mb": null}'])
    expect(r.codigo).toBe(0)
    expect(r.escritas(FUSIONAR_LIMITES)).toEqual([['nucleo', '{"miembros":25,"almacenamiento_mb":null}']])
    expect((await correr(['--limites', 'ia', '{"ia_dia_equipo": 9}'])).codigo).toBe(1)
  })

  it('--listar muestra nucleo activo con sus límites y los demás del registro', async () => {
    const r = await correr(['--listar'], { filas: [fila('nucleo', true, { miembros: 10 }), fila('correo', false), fila('chat', false), fila('viejo', true)] })
    expect(r.codigo).toBe(0)
    expect(r.salida).toContain('nucleo · activo · límites {"miembros":10}')
    expect(r.salida).toContain('correo · inactivo · límites {}')
    expect(r.salida).toContain('chat · planeado · límites {}')
    expect(r.salida).toContain('ventas · planeado')
    expect(r.salida).toContain('viejo · fuera del registro · activo')
  })

  it('--listar avisa las correcciones pendientes de un módulo activo y no las de uno inactivo ni planeado', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    writeFileSync(join(carpeta, '21b-crm-correccion.sql'), 'select 2;\n')
    writeFileSync(join(carpeta, '11b-chat-correccion.sql'), 'select 2;\n')
    const filas = [fila('nucleo'), fila('crm'), fila('chat')]
    const r = await correr(['--listar'], { filas, aplicados: ['21-crm.sql', '11-chat.sql'] })
    expect(r.codigo).toBe(0)
    expect(r.salida).toContain('crm · activo · límites {} · correcciones pendientes: 21b-crm-correccion.sql')
    expect(r.salida).toContain('chat · planeado · límites {}')
    expect(r.aplicadas).toEqual([])
    const alDia = await correr(['--listar'], { filas, aplicados: ['21-crm.sql', '21b-crm-correccion.sql'] })
    expect(alDia.salida).toContain('crm · activo · límites {}')
    const inactivo = await correr(['--listar'], { filas: [fila('nucleo'), fila('crm', false)], aplicados: ['21-crm.sql'] })
    expect(inactivo.salida).toContain('crm · inactivo · límites {}')
  })
})

// BL-01b: terceros (25) declara un puente con crm (21) en un registro de prueba;
// la carpeta lleva los archivos falsos. Los slugs son reales: lo que el registro
// real decide (dependencias, estado) sigue leyéndose del registro real.
describe('modulos.mjs: puentes', () => {
  const PUENTE = ['25b-puente.sql', '25c-puente-otra.sql']
  const registro = MODULOS.map((m) => (m.slug === 'terceros' ? { ...m, puentes: { crm: PUENTE } } : m))
  const en = (...nombres) => nombres.map((n) => join(carpeta, n))
  const CRM = ['21-crm.sql', '21b-crm-correccion.sql']

  beforeEach(() => {
    for (const n of [...CRM, '25-terceros.sql', ...PUENTE]) writeFileSync(join(carpeta, n), 'select 1;\n')
  })

  it('archivosDeModulo no trae un NNb ni un NNc declarados en puentes', () => {
    expect(archivosDeModulo(moduloPorSlug('terceros'), carpeta, registro)).toEqual(['25-terceros.sql'])
    expect(archivosDeModulo(moduloPorSlug('terceros'), carpeta)).toEqual(['25-terceros.sql', ...PUENTE])
    expect(archivosDeModulo(moduloPorSlug('crm'), carpeta, registro)).toEqual(CRM)
  })

  it('puentesDe devuelve la pareja desde los dos lados y solo con el otro activo', () => {
    expect(puentesDe('terceros', ['crm'], registro)).toEqual([{ otro: 'crm', archivos: PUENTE }])
    expect(puentesDe('crm', ['terceros'], registro)).toEqual([{ otro: 'terceros', archivos: PUENTE }])
    expect(puentesDe('terceros', ['productos'], registro)).toEqual([])
    expect(puentesDe('terceros', ['crm'])).toEqual([])
  })

  it('solo el módulo que declara: sin la pareja activa no aplica el puente', async () => {
    const r = await correr(['--activar', 'terceros'], { registro })
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual(en('25-terceros.sql'))
  })

  it('pareja instalada pero inactiva: tampoco aplica el puente', async () => {
    const r = await correr(['--activar', 'terceros'], { registro, filas: [fila('nucleo'), fila('crm', false)], aplicados: CRM })
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual(en('25-terceros.sql'))
  })

  it('la pareja activa primero y el declarante después: aplica el módulo, las correcciones pendientes de la pareja y luego el puente', async () => {
    const r = await correr(['--activar', 'terceros'], { registro, filas: [fila('nucleo'), fila('crm')], aplicados: ['21-crm.sql'] })
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual(en('25-terceros.sql', '21b-crm-correccion.sql', ...PUENTE))
    expect(r.escritas(INSERT_MODULO)).toEqual([['terceros', '{}']])
  })

  it('el declarante primero y la pareja después: aplica el módulo y su corrección, luego el puente', async () => {
    const r = await correr(['--activar', 'crm'], { registro, filas: [fila('nucleo'), fila('terceros')], aplicados: ['25-terceros.sql'] })
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual(en(...CRM, ...PUENTE))
  })

  it('con todo aplicado no repite nada', async () => {
    const r = await correr(['--activar', 'crm'], { registro, filas: [fila('nucleo'), fila('terceros')], aplicados: [...CRM, '25-terceros.sql', ...PUENTE] })
    expect(r.codigo).toBe(0)
    expect(r.aplicadas).toEqual([])
  })

  it('una corrección de la pareja que falla detiene antes del puente y deja el módulo inactivo', async () => {
    const r = await correr(['--activar', 'terceros'], { registro, filas: [fila('nucleo'), fila('crm')], aplicados: ['21-crm.sql'], fallan: ['21b-crm-correccion.sql'] })
    expect(r.codigo).toBe(1)
    expect(r.aplicadas).toEqual(en('25-terceros.sql', '21b-crm-correccion.sql'))
    expect(r.errores).toEqual(['DIFIERE no se aplicó 21b-crm-correccion.sql (corrección de crm, requisito del puente): el módulo terceros sigue inactivo'])
    expect(r.escritas(INSERT_MODULO)).toEqual([])
    expect(r.escritas(ACTIVAR_MODULO)).toEqual([])
  })

  it('un puente que falla deja el módulo inactivo, o con la corrección pendiente si ya estaba activo', async () => {
    const config = { registro, filas: [fila('nucleo'), fila('crm')], aplicados: CRM, fallan: ['25b-puente.sql'] }
    const nuevo = await correr(['--activar', 'terceros'], config)
    expect(nuevo.codigo).toBe(1)
    expect(nuevo.aplicadas).toEqual(en('25-terceros.sql', '25b-puente.sql'))
    expect(nuevo.errores).toEqual(['DIFIERE no se aplicó 25b-puente.sql: el módulo terceros sigue inactivo'])
    expect(nuevo.escritas(INSERT_MODULO)).toEqual([])
    expect(nuevo.escritas(ACTIVAR_MODULO)).toEqual([])

    const activo = await correr(['--activar', 'terceros'], { ...config, filas: [fila('nucleo'), fila('crm'), fila('terceros')], aplicados: [...CRM, '25-terceros.sql'] })
    expect(activo.codigo).toBe(1)
    expect(activo.errores).toEqual(['DIFIERE no se aplicó 25b-puente.sql: el módulo terceros queda con esa corrección pendiente'])
    expect(activo.escritas(ACTIVAR_MODULO)).toEqual([])
  })

  it('--listar muestra los puentes pendientes, con las correcciones de la pareja que el puente necesita', async () => {
    const filas = [fila('nucleo'), fila('crm'), fila('terceros')]
    const r = await correr(['--listar'], { registro, filas, aplicados: ['21-crm.sql', '25-terceros.sql'] })
    expect(r.salida).toContain('terceros · activo · límites {} · puentes pendientes: 21b-crm-correccion.sql, 25b-puente.sql, 25c-puente-otra.sql')
    expect(r.salida).toContain('crm · activo · límites {} · correcciones pendientes: 21b-crm-correccion.sql · puentes pendientes: 25b-puente.sql, 25c-puente-otra.sql')
    const alDia = await correr(['--listar'], { registro, filas, aplicados: [...CRM, '25-terceros.sql', ...PUENTE] })
    expect(alDia.salida.join('\n')).not.toMatch(/pendientes/)
    // Con la pareja inactiva no hay puente que avisar
    const inactiva = await correr(['--listar'], { registro, filas: [fila('nucleo'), fila('crm', false), fila('terceros')], aplicados: ['25-terceros.sql'] })
    expect(inactiva.salida.join('\n')).not.toMatch(/puentes pendientes/)
  })
})

// B2: activar y desactivar se serializan con un bloqueo asesor de sesión
describe('modulos.mjs: bloqueo de instalación', () => {
  const textos = (r) => r.cliente.ejecutadas.map((e) => e.texto)

  it('lo pide antes de la primera lectura de modulos_instalacion y lo suelta al final, en --activar, --desactivar y --limites', async () => {
    const casos = [
      [['--activar', 'ia'], {}],
      [['--desactivar', 'ia'], { filas: [fila('nucleo'), fila('ia')] }],
      [['--limites', 'nucleo', '{"miembros": 25}'], {}],
    ]
    for (const [argv, config] of casos) {
      const r = await correr(argv, config)
      expect(r.codigo, argv.join(' ')).toBe(0)
      const t = textos(r)
      expect(t.filter((x) => x === CONSULTA_BLOQUEO), argv.join(' ')).toHaveLength(1)
      expect(t.indexOf(CONSULTA_BLOQUEO)).toBeLessThan(t.indexOf(CONSULTA_FILAS))
      expect(t.slice(-2)).toEqual([CONSULTA_DESBLOQUEO, 'END'])
    }
  })

  it('si no lo obtiene sale con 1 sin leer, aplicar ni marcar nada', async () => {
    writeFileSync(join(carpeta, '21-crm.sql'), 'select 1;\n')
    for (const argv of [['--activar', 'crm'], ['--desactivar', 'ia'], ['--limites', 'nucleo', '{"miembros": 25}']]) {
      const r = await correr(argv, { bloqueo: false, filas: [fila('nucleo'), fila('ia')] })
      expect(r.codigo, argv.join(' ')).toBe(1)
      expect(r.errores).toEqual(['DIFIERE otra activación o desactivación está en curso; repítela cuando termine'])
      expect(r.aplicadas).toEqual([])
      const t = textos(r)
      expect(t).not.toContain(CONSULTA_FILAS)
      for (const q of [INSERT_MODULO, ACTIVAR_MODULO, DESACTIVAR_MODULO, FUSIONAR_LIMITES]) expect(t).not.toContain(q)
      // No lo tomó, así que tampoco lo suelta
      expect(t).not.toContain(CONSULTA_DESBLOQUEO)
    }
  })

  it('--listar no lo pide', async () => {
    const r = await correr(['--listar'])
    expect(r.codigo).toBe(0)
    expect(textos(r)).not.toContain(CONSULTA_BLOQUEO)
    expect(textos(r)).not.toContain(CONSULTA_DESBLOQUEO)
  })

  it('un fallo lo suelta igual; si el desbloqueo falla, no importa', async () => {
    const r = await correr(['--desactivar', 'ia'], { filas: [fila('nucleo'), fila('ia')], fallaEn: DESACTIVAR_MODULO })
    expect(r.codigo).toBe(1)
    expect(textos(r).slice(-2)).toEqual([CONSULTA_DESBLOQUEO, 'END'])
    const sinSoltar = await correr(['--limites', 'nucleo', '{"miembros": 25}'], { fallaEn: CONSULTA_DESBLOQUEO })
    expect(sinSoltar.codigo).toBe(0)
    expect(textos(sinSoltar).at(-1)).toBe('END')
  })

  it('el error de la guarda del 29b al desactivar sale con 1 y muestra su mensaje', async () => {
    const mensajeError = 'compras_existencias_vinculadas: hay recepciones de Compras que movieron existencias; anúlalas antes de desactivar Existencias'
    const r = await correr(['--desactivar', 'inventario'], { filas: [fila('nucleo'), fila('productos'), fila('inventario')], fallaEn: DESACTIVAR_MODULO, mensajeError })
    expect(r.codigo).toBe(1)
    expect(r.errores).toEqual([`DIFIERE ${mensajeError}`])
    expect(r.salida.join('\n')).not.toMatch(/inventario inactivo/)
  })
})

describe('modulos.mjs: cadena de conexión', () => {
  it('sin SUPABASE_DB_URL sale con 2 sin conectar', async () => {
    const r = await correr(['--listar'], { env: {} })
    expect(r.codigo).toBe(2)
    expect(r.errores[0]).toMatch(/Falta SUPABASE_DB_URL/)
  })

  it('un error de sql sale con 1 y no muestra la cadena ni la contraseña', async () => {
    const r = await correr(['--listar'], { fallaEn: CONSULTA_FILAS })
    expect(r.codigo).toBe(1)
    expect(r.texto).not.toContain(CADENA)
    expect(r.texto).not.toContain(CLAVE)
    expect(r.texto).not.toContain(encodeURIComponent(CLAVE))
  })
})

// postgres.js serializa con JSON.stringify todo parámetro cuyo tipo inferido
// es jsonb: un texto JSON llegaría doblemente codificado (una cadena, no un
// objeto) y el check de limites lo rechaza. Por eso el parámetro viaja como
// text y la base lo convierte. Visto en la primera instalación real (0.2.7).
describe('parámetros jsonb de modulos.mjs', () => {
  it('los límites viajan como text y se convierten en la base', () => {
    for (const q of [INSERT_MODULO, ACTIVAR_MODULO, FUSIONAR_LIMITES]) {
      expect(q).toContain('$2::text::jsonb')
      expect(q).not.toMatch(/\$2::jsonb/)
    }
  })
})

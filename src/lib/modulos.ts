// Registro de módulos del producto: la fuente única de qué módulos existen,
// qué permisos, widgets, acciones del proxy y tablas cubre cada uno, de qué
// depende y qué límites admite. Lo leen el shell, las funciones y los scripts
// del instalador (Node 24 sin flags): por eso es TypeScript puro con sintaxis
// borrable (sin enum, sin namespace, sin imports). La parte React (rutas
// perezosas, proveedores de Ctrl+K) vive aparte, en src/modulos/<slug>/.
//
// «depende» es una dependencia dura (PP-DEC-22): solo el módulo cuyo modelo
// se lee de verdad; el script de módulos la exige y, si falta, informa el
// orden de activación. «integra» es una relación blanda: no bloquea la
// activación y declara el puente que se aplicará cuando ambos módulos estén
// activos (los puentes llegan con la fase de cada módulo; hoy solo están
// declarados). Los módulos ERP previstos (PP-DEC-13) figuran con estado
// 'planeado' para que el registro sea la fuente única desde el primer día; no
// se pueden activar. Los módulos traídos del portal de origen cuyo archivo de
// esquema todavía no existe también quedan 'planeado' hasta portarse
// (PP-DEC-21): conservan su declaración completa y su archivo previsto en sql.

export type Conector = 'crm' | 'archivos' | 'correo' | 'calendario' | 'facturacion' | 'licitaciones' | 'cambio'
export type TipoLimite = 'entero' | 'lista'
export type EstadoModulo = 'disponible' | 'planeado'

export type Permiso = {
  clave: string
  etiqueta: string
}

export type Modulo = {
  slug: string
  nombre: string
  // Clave de ICONOS_LINEA (iconos de línea del shell)
  icono: string
  // Ruta base en React, o null si el módulo es una capacidad sin pantalla
  ruta: string | null
  estado: EstadoModulo
  // Claves app_<slug> y de acción (verbo_objeto), con etiqueta para la matriz de roles
  permisos: Permiso[]
  // Claves de portal_widgets que aporta
  widgets: string[]
  // Acciones del proxy de conectores que le pertenecen
  acciones: string[]
  // Tablas que cubre la política restrictiva modulo_<slug>
  tablas: string[]
  // Archivo de esquema del módulo en supabase/esquema/, o null si no tiene
  sql: string | null
  depende: string[]
  integra: string[]
  // Por cada módulo de «integra» con el que hay archivos propios, la lista de
  // archivos del puente en orden de aplicación (BL-01b). Lo declara el módulo
  // que llega después, una sola vez por pareja; el instalador los aplica
  // cuando los dos módulos están activos y archivosDeModulo los excluye
  puentes?: Readonly<Record<string, readonly string[]>>
  conectores: Conector[]
  // Claves admitidas en modulos_instalacion.limites y su tipo (null = sin límite)
  limites: Record<string, TipoLimite>
  manual?: { version: number }
}

export const NUCLEO = 'nucleo'

const planeado = (slug: string, nombre: string, depende: string[], integra: string[] = [], conectores: Conector[] = []): Modulo => ({
  slug,
  nombre,
  icono: slug,
  ruta: `/${slug}`,
  estado: 'planeado',
  permisos: [{ clave: `app_${slug}`, etiqueta: `Ver ${nombre}` }],
  widgets: [],
  acciones: [],
  tablas: [],
  sql: null,
  depende,
  integra,
  conectores,
  limites: {},
})

export const MODULOS: readonly Modulo[] = [
  {
    slug: NUCLEO,
    nombre: 'Núcleo',
    icono: 'inicio',
    ruta: '/',
    estado: 'disponible',
    permisos: [
      { clave: 'manage_members', etiqueta: 'Gestionar miembros' },
      { clave: 'manage_roles', etiqueta: 'Gestionar roles y permisos' },
      { clave: 'manage_connectors', etiqueta: 'Gestionar conectores' },
      { clave: 'view_credentials', etiqueta: 'Ver credenciales compartidas' },
      { clave: 'manage_credentials', etiqueta: 'Gestionar credenciales compartidas' },
      { clave: 'gestionar_series', etiqueta: 'Gestionar series de numeración' },
    ],
    // Solo lo que el shell sabe pintar (src/lib/widgets.ts); pendientes y
    // cumpleaños llegan cuando se porten sus widgets
    widgets: ['clock'],
    acciones: ['list-members', 'instalacion-estado-conectores'],
    // Siempre activo: sus tablas (00 a 09) no llevan política modulo_*
    tablas: [],
    sql: null,
    depende: [],
    integra: [],
    conectores: ['correo'],
    limites: { miembros: 'entero', almacenamiento_mb: 'entero', retencion_uso_dias: 'entero' },
  },
  {
    slug: 'ia',
    nombre: 'IA',
    icono: 'ia',
    ruta: null,
    estado: 'disponible',
    permisos: [],
    widgets: [],
    acciones: ['ia-respaldo'],
    tablas: [],
    sql: null,
    depende: [],
    integra: [],
    conectores: [],
    limites: { ia_hora_miembro: 'entero', ia_dia_equipo: 'entero' },
  },
  {
    slug: 'calendario',
    nombre: 'Calendario',
    icono: 'calendario',
    ruta: '/calendario',
    estado: 'planeado',
    permisos: [
      { clave: 'app_calendario', etiqueta: 'Ver Calendario' },
      { clave: 'manage_calendars', etiqueta: 'Gestionar calendarios suscritos' },
    ],
    widgets: ['reuniones'],
    acciones: ['list-calendars', 'add-calendar', 'remove-calendar', 'create-event', 'update-event', 'delete-event'],
    tablas: ['calendar_events', 'calendar_subscriptions', 'calendar_feed_tokens', 'event_attendees'],
    sql: '10-calendario.sql',
    depende: [],
    integra: [],
    conectores: ['calendario'],
    limites: {},
  },
  {
    slug: 'chat',
    nombre: 'Chat',
    icono: 'chat',
    ruta: '/chat',
    estado: 'planeado',
    permisos: [{ clave: 'app_chat', etiqueta: 'Ver Chat' }],
    widgets: [],
    acciones: [],
    tablas: ['chat_channels', 'chat_messages', 'member_status'],
    sql: '11-chat.sql',
    depende: [],
    integra: [],
    conectores: [],
    limites: {},
  },
  {
    slug: 'correo',
    nombre: 'Correo',
    icono: 'correo',
    ruta: '/correo',
    estado: 'disponible',
    permisos: [
      { clave: 'app_correo', etiqueta: 'Ver Correo' },
      { clave: 'view_mail', etiqueta: 'Leer los buzones del equipo' },
    ],
    widgets: [],
    acciones: [],
    // Sin tablas propias hasta la fase 0.2 (comunicación)
    tablas: [],
    sql: null,
    depende: [],
    integra: [],
    conectores: ['correo'],
    limites: { buzones: 'lista' },
  },
  {
    slug: 'proyectos',
    nombre: 'Proyectos',
    icono: 'proyectos',
    ruta: '/proyectos',
    estado: 'planeado',
    permisos: [
      { clave: 'app_proyectos', etiqueta: 'Ver Proyectos' },
      { clave: 'edit_projects', etiqueta: 'Editar proyectos' },
      { clave: 'delete_projects', etiqueta: 'Borrar proyectos' },
    ],
    widgets: ['proyectos'],
    acciones: ['sync-drive-v2', 'project-files', 'create-project-v2', 'drive-status', 'rename-project-folder', 'delete-project', 'reporte-proyecto', 'reportes'],
    tablas: ['projects', 'project_subtasks', 'project_log', 'project_oc', 'project_reports', 'seguimiento_resumenes'],
    sql: '20-proyectos.sql',
    depende: [],
    integra: [],
    conectores: ['archivos'],
    limites: {},
  },
  {
    slug: 'disenos',
    nombre: 'Diseños',
    icono: 'disenos',
    ruta: '/disenos',
    estado: 'planeado',
    permisos: [{ clave: 'app_disenos', etiqueta: 'Ver Diseños' }],
    widgets: [],
    acciones: [],
    // Trabaja sobre las subtareas de proyectos
    tablas: [],
    sql: null,
    depende: ['proyectos'],
    integra: [],
    conectores: [],
    limites: {},
  },
  {
    slug: 'manuales',
    nombre: 'Manuales',
    icono: 'manuales',
    ruta: '/manuales',
    estado: 'planeado',
    permisos: [{ clave: 'app_manuales', etiqueta: 'Ver Manuales' }],
    widgets: [],
    acciones: [],
    tablas: ['manual_reads'],
    sql: '13-manuales.sql',
    depende: [],
    integra: [],
    conectores: [],
    limites: {},
  },
  {
    // Catálogo (fase 0.7, docs/modulos/productos.md): esquema en
    // 22-catalogo.sql y pantallas en src/modulos/productos/. Lo leen también
    // los módulos que dependen de él (productos_puede_leer).
    slug: 'productos',
    nombre: 'Inventario',
    icono: 'productos',
    ruta: '/productos',
    estado: 'disponible',
    permisos: [
      { clave: 'app_productos', etiqueta: 'Ver Inventario' },
      { clave: 'edit_productos', etiqueta: 'Editar productos, categorías y unidades' },
    ],
    widgets: [],
    acciones: [],
    tablas: [
      'productos', 'productos_categorias', 'productos_unidades', 'productos_conversiones',
      'productos_impuestos', 'productos_cambios', 'productos_lineas',
    ],
    sql: '22-catalogo.sql',
    depende: [],
    integra: [],
    conectores: [],
    limites: {},
  },
  {
    // CRM nativo (PP-DEC-18): cuentas (personas atendidas y empresas),
    // contactos, actividades e historial en tablas propias. Los datos de salud
    // de una persona van cifrados y aparte, con permisos solo-admin y MFA
    // (PP-DEC-19). El conector 'crm' queda como hueco para un CRM externo.
    slug: 'crm',
    nombre: 'CRM',
    icono: 'crm',
    ruta: '/crm',
    estado: 'disponible',
    permisos: [
      { clave: 'app_crm', etiqueta: 'Ver CRM' },
      { clave: 'edit_crm', etiqueta: 'Editar cuentas, contactos y actividades' },
      { clave: 'exportar_crm', etiqueta: 'Exportar cuentas' },
      { clave: 'ver_salud', etiqueta: 'Ver datos de salud' },
      { clave: 'edit_salud', etiqueta: 'Editar datos de salud' },
    ],
    widgets: [],
    acciones: [],
    tablas: [
      'crm_cuentas', 'crm_contactos', 'crm_actividades', 'crm_campos_def', 'crm_cambios', 'crm_vinculos_externos',
      'crm_salud', 'crm_consentimientos', 'crm_accesos_salud',
    ],
    sql: '21-crm.sql',
    depende: [],
    integra: [],
    conectores: ['crm'],
    limites: {},
  },
  {
    // Terceros (fase 0.7, docs/modulos/terceros.md): personas naturales y
    // jurídicas con las que se compra, vende o se relaciona la empresa, con
    // roles de cliente y proveedor. Esquema en 25-terceros.sql; no depende del
    // CRM (el vínculo con una cuenta llega con 25b, después de Compras). Lo
    // leen también los módulos que dependen de él (terceros_puede_leer). Sin
    // icono propio en el shell: usa el del CRM.
    slug: 'terceros',
    nombre: 'Terceros',
    icono: 'crm',
    ruta: '/terceros',
    estado: 'disponible',
    permisos: [
      { clave: 'app_terceros', etiqueta: 'Ver Terceros' },
      { clave: 'edit_terceros', etiqueta: 'Editar terceros' },
      { clave: 'exportar_terceros', etiqueta: 'Exportar terceros' },
    ],
    widgets: [],
    acciones: [],
    tablas: ['terceros', 'terceros_roles', 'terceros_contactos', 'terceros_cambios'],
    sql: '25-terceros.sql',
    depende: [],
    integra: ['crm'],
    conectores: [],
    limites: {},
  },
  {
    slug: 'cotizador',
    nombre: 'Cotizador',
    icono: 'cotizador',
    ruta: '/cotizador',
    estado: 'planeado',
    permisos: [{ clave: 'app_cotizador', etiqueta: 'Ver Cotizador' }],
    widgets: [],
    acciones: [],
    tablas: ['quote_drafts', 'crm_clients'],
    sql: '23-cotizador.sql',
    depende: ['productos'],
    integra: ['crm'],
    conectores: [],
    limites: {},
  },
  {
    slug: 'gerencia',
    nombre: 'Gerencia',
    icono: 'gerencia',
    ruta: '/gerencia',
    estado: 'planeado',
    permisos: [
      { clave: 'app_gerencia', etiqueta: 'Ver Gerencia' },
      { clave: 'view_billing', etiqueta: 'Ver facturación' },
    ],
    widgets: ['facturacion'],
    acciones: ['facturacion-resumen', 'client-projects', 'list-invoices', 'client-invoices', 'facturas-lista', 'facturas-por-tipo', 'resumen-gerencia'],
    tablas: ['facturas', 'factura_lineas', 'factura_vinculos'],
    sql: '26-gerencia.sql',
    depende: ['proyectos'],
    integra: [],
    conectores: ['facturacion'],
    limites: {},
  },
  {
    slug: 'licitaciones',
    nombre: 'Licitaciones',
    icono: 'licitaciones',
    ruta: '/licitaciones',
    estado: 'planeado',
    permisos: [
      { clave: 'app_licitaciones', etiqueta: 'Ver Licitaciones' },
      { clave: 'edit_tender_offers', etiqueta: 'Editar oportunidades y ofertas' },
      { clave: 'delete_tender_offers', etiqueta: 'Eliminar oportunidades y ofertas' },
    ],
    widgets: [],
    acciones: ['crear-oportunidad', 'reporte-oportunidad'],
    tablas: [
      'tenders', 'tender_opportunities', 'tender_offers', 'tender_alerts', 'tender_dismissals', 'tender_notifications',
      'tender_opportunity_reports', 'tender_portal_settings', 'opportunities',
    ],
    sql: '27-licitaciones.sql',
    depende: [],
    integra: ['proyectos'],
    conectores: ['licitaciones'],
    limites: { fuentes: 'lista' },
  },
  {
    slug: 'sitio-web',
    nombre: 'Sitio web',
    icono: 'sitio-web',
    ruta: '/sitio-web',
    estado: 'planeado',
    permisos: [
      { clave: 'app_sitio-web', etiqueta: 'Ver Sitio web' },
      { clave: 'manage_blog', etiqueta: 'Gestionar el blog' },
      // Proyectos de referencia, marcas, aviso y analítica del sitio, como en
      // el grupo «Sitio web» de team-portal (migraciones 6, 7, 41, 60 y 65)
      { clave: 'manage_projects', etiqueta: 'Gestionar proyectos de referencia' },
      { clave: 'manage_brands', etiqueta: 'Gestionar marcas del sitio' },
      { clave: 'manage_notice', etiqueta: 'Gestionar el aviso del sitio' },
      { clave: 'manage_leads', etiqueta: 'Gestionar contactos del sitio' },
      { clave: 'view_analytics', etiqueta: 'Ver analítica del sitio' },
    ],
    widgets: [],
    acciones: ['blog-draft', 'lead-reply'],
    tablas: ['blog_posts', 'site_brands', 'site_events', 'site_leads', 'site_leads_sal', 'site_notice', 'site_projects', 'site_visits'],
    sql: '28-sitio-web.sql',
    depende: [],
    integra: [],
    conectores: [],
    limites: {},
  },
  // Módulos ERP previstos (fases 0.7 a 0.11), solo en el producto. Duro solo
  // el modelo que se lee: el catálogo (productos) y los terceros (el módulo
  // terceros, D-3 opción c); lo demás es blando (PP-DEC-22).
  // Una pyme de servicios activa facturación sin inventario ni compras.
  {
    // Existencias (fase 0.7, docs/modulos/inventario.md). El slug «inventario»
    // es este módulo; «Inventario» en pantalla es productos. Sin icono propio
    // en el shell: usa el de productos.
    slug: 'inventario',
    nombre: 'Existencias',
    icono: 'productos',
    ruta: '/inventario',
    estado: 'disponible',
    permisos: [
      { clave: 'app_inventario', etiqueta: 'Ver Existencias' },
      { clave: 'edit_inventario', etiqueta: 'Crear y editar documentos de existencias' },
      { clave: 'publicar_inventario', etiqueta: 'Publicar y anular documentos de existencias' },
      { clave: 'ver_costos', etiqueta: 'Ver costos' },
    ],
    widgets: [],
    acciones: [],
    tablas: [
      'inventario_bodegas', 'inventario_lotes', 'inventario_documentos', 'inventario_lineas',
      'inventario_lineas_costos', 'inventario_movimientos', 'inventario_movimientos_valor',
      'inventario_saldos', 'inventario_costos', 'inventario_niveles',
    ],
    sql: '24-inventario.sql',
    depende: ['productos'],
    integra: ['compras', 'ventas'],
    conectores: [],
    limites: {},
  },
  {
    // Compras (fase 0.7, docs/modulos/compras.md): órdenes de compra con
    // aprobación por monto y recepciones. Esquema en 29-compras.sql; el
    // puente con Existencias (29b) lo aplica el instalador cuando los dos
    // están activos. Sin icono propio en el shell: usa el de productos.
    slug: 'compras',
    nombre: 'Compras',
    icono: 'productos',
    ruta: '/compras',
    estado: 'disponible',
    permisos: [
      { clave: 'app_compras', etiqueta: 'Ver Compras' },
      { clave: 'edit_compras', etiqueta: 'Crear y editar órdenes de compra' },
      { clave: 'aprobar_compras', etiqueta: 'Aprobar órdenes de compra' },
      { clave: 'recibir_compras', etiqueta: 'Recibir órdenes de compra' },
    ],
    widgets: [],
    acciones: [],
    tablas: [
      'compras_ordenes', 'compras_ordenes_lineas', 'compras_ordenes_impuestos',
      'compras_recepciones', 'compras_recepciones_lineas',
    ],
    sql: '29-compras.sql',
    depende: ['productos', 'terceros'],
    integra: ['inventario'],
    puentes: { inventario: ['29b-compras-inventario.sql'] },
    conectores: [],
    limites: {},
  },
  planeado('ventas', 'Ventas', ['productos', 'terceros'], ['cotizador', 'inventario', 'crm']),
  planeado('facturacion', 'Facturación', ['productos', 'terceros'], ['ventas', 'compras'], ['facturacion']),
  planeado('cartera', 'Cartera', ['facturacion']),
  planeado('contabilidad', 'Contabilidad', [], ['facturacion', 'cartera', 'inventario']),
  planeado('rrhh', 'Recursos humanos', []),
]

const POR_SLUG: ReadonlyMap<string, Modulo> = new Map(MODULOS.map((m) => [m.slug, m]))

export type Validacion = { ok: boolean; errores: string[] }

export function moduloPorSlug(slug: string): Modulo | undefined {
  return POR_SLUG.get(slug)
}

// Reglas de las declaraciones «puentes» de un registro (7.1 de compras.md):
// `existe` dice si un archivo está en supabase/esquema. Devuelve los errores.
export function erroresDePuentes(registro: readonly Modulo[], existe: (archivo: string) => boolean): string[] {
  const errores: string[] = []
  const porSlug = new Map(registro.map((m) => [m.slug, m]))
  for (const m of registro) {
    for (const [otro, archivos] of Object.entries(m.puentes ?? {})) {
      const id = `${m.slug}.puentes.${otro}`
      if (!m.integra.includes(otro)) errores.push(`${id}: ${otro} no está en integra`)
      if (!archivos.length) errores.push(`${id}: lista vacía`)
      if (new Set(archivos).size !== archivos.length) errores.push(`${id}: archivos repetidos`)
      const numero = /^(\d+)-/.exec(m.sql ?? '')?.[1]
      for (const a of archivos) {
        const n = /^(\d+)[a-z]-/.exec(a)?.[1]
        if (!numero || n !== numero) errores.push(`${id}: ${a} no empieza por el número del sql del módulo y una letra`)
        if (m.estado === 'disponible' && !existe(a)) errores.push(`${id}: falta supabase/esquema/${a}`)
      }
      if (porSlug.get(otro)?.puentes?.[m.slug]) errores.push(`${id}: la pareja la declaran los dos módulos`)
      if (m.estado === 'disponible' && porSlug.get(otro)?.estado === 'planeado') errores.push(`${id}: ${otro} está planeado`)
    }
  }
  return errores
}

// Dependencias duras de un módulo, directas e indirectas, en orden de
// activación (cada una antes de quien la necesita).
export function dependenciasDe(slug: string): string[] {
  const salida: string[] = []
  const visitar = (s: string, camino: string[]) => {
    const m = POR_SLUG.get(s)
    if (!m) return
    for (const d of m.depende) {
      if (camino.includes(d)) continue
      visitar(d, [...camino, d])
      if (!salida.includes(d)) salida.push(d)
    }
  }
  visitar(slug, [slug])
  return salida
}

// Módulos que dependen de este, directa o indirectamente, en orden de
// desactivación (el más lejano primero).
export function dependientesDe(slug: string): string[] {
  const directos = (s: string) => MODULOS.filter((m) => m.depende.includes(s)).map((m) => m.slug)
  const salida: string[] = []
  const visitar = (s: string, camino: string[]) => {
    for (const d of directos(s)) {
      if (camino.includes(d)) continue
      visitar(d, [...camino, d])
      if (!salida.includes(d)) salida.push(d)
    }
  }
  visitar(slug, [slug])
  // Los recogidos en postorden van de la hoja a la raíz, que es el orden pedido
  return salida
}

// Un módulo planeado (o fuera del registro) no cuenta como activo aunque su
// fila lo esté: sin su esquema no hay nada que usar (falla cerrado)
export function estaActivo(activos: readonly string[], slug: string): boolean {
  return slug === NUCLEO || (activos.includes(slug) && POR_SLUG.get(slug)?.estado === 'disponible')
}

// Orden en que hay que activar lo que falta para tener este módulo: sus
// dependencias duras inactivas (cada una antes de quien la necesita) y al
// final el propio. No mira el estado: quien lo muestre marca los planeados.
export function ordenDeActivacion(activos: readonly string[], slug: string): string[] {
  return [...dependenciasDe(slug).filter((d) => !estaActivo(activos, d)), slug]
}

export function validarActivacion(activos: readonly string[], slug: string): Validacion {
  const m = POR_SLUG.get(slug)
  if (!m) return { ok: false, errores: [`módulo desconocido: ${slug}`] }
  if (m.estado === 'planeado') return { ok: false, errores: [`módulo planeado, todavía sin fase: ${slug}`] }
  const faltan = m.depende.filter((d) => !estaActivo(activos, d))
  if (faltan.length) return { ok: false, errores: faltan.map((d) => `depende de ${d}, que no está activo`) }
  return { ok: true, errores: [] }
}

// Con cascada, «orden» trae los dependientes activos (el más lejano primero)
// y al final el propio módulo.
export function validarDesactivacion(activos: readonly string[], slug: string, cascada = false): Validacion & { orden: string[] } {
  const m = POR_SLUG.get(slug)
  if (!m) return { ok: false, errores: [`módulo desconocido: ${slug}`], orden: [] }
  if (slug === NUCLEO) return { ok: false, errores: ['el núcleo no se desactiva'], orden: [] }
  if (!activos.includes(slug)) return { ok: true, errores: [], orden: [] }
  const dependientes = dependientesDe(slug).filter((d) => activos.includes(d))
  if (dependientes.length && !cascada) {
    return { ok: false, errores: dependientes.map((d) => `${d} depende de ${slug}; usa --cascada para desactivarlo también`), orden: [] }
  }
  return { ok: true, errores: [], orden: [...dependientes, slug] }
}

export function validarLimites(slug: string, limites: Record<string, unknown>): Validacion {
  const m = POR_SLUG.get(slug)
  if (!m) return { ok: false, errores: [`módulo desconocido: ${slug}`] }
  const errores: string[] = []
  for (const clave of Object.keys(limites)) {
    if (!Object.prototype.hasOwnProperty.call(m.limites, clave)) {
      errores.push(`límite no declarado por ${slug}: ${clave}`)
      continue
    }
    const valor = limites[clave]
    if (valor === null) continue
    const tipo = m.limites[clave]
    // isSafeInteger: un número mayor que bigint rompería limite_modulo en cada alta
    if (tipo === 'entero' && !(Number.isSafeInteger(valor) && (valor as number) >= 0)) errores.push(`${clave} debe ser un entero entre 0 y ${Number.MAX_SAFE_INTEGER} o null`)
    if (tipo === 'lista' && !(Array.isArray(valor) && valor.every((v) => typeof v === 'string'))) errores.push(`${clave} debe ser una lista de textos o null`)
  }
  return { ok: errores.length === 0, errores }
}

export function widgetsActivos(activos: readonly string[]): string[] {
  return MODULOS.filter((m) => estaActivo(activos, m.slug)).flatMap((m) => m.widgets)
}

export function accionesDe(slug: string): string[] {
  return [...(POR_SLUG.get(slug)?.acciones ?? [])]
}

export function moduloDeAccion(accion: string): string | undefined {
  return MODULOS.find((m) => m.acciones.includes(accion))?.slug
}

export function tablasDe(slug: string): string[] {
  return [...(POR_SLUG.get(slug)?.tablas ?? [])]
}

// Visibilidad de un módulo (PP-VIS), pura. El núcleo lo ve todo el mundo. Un
// módulo inactivo o planeado no lo ve nadie, ni un administrador. Activo, lo
// ve el admin y quien tenga su permiso app_<slug>; un módulo que no declara
// app_<slug> (una capacidad como ia) lo ve cualquier miembro. Es solo la
// interfaz: has_modulo y las políticas modulo_* deciden en la base.
export function puedeVerModulo(
  slug: string,
  roles: readonly string[] | null,
  permisos: readonly string[] | null,
  activos: readonly string[],
): boolean {
  if (slug === NUCLEO) return true
  const m = POR_SLUG.get(slug)
  if (!m || m.estado !== 'disponible' || !activos.includes(slug)) return false
  if ((roles ?? []).includes('admin')) return true
  const clave = `app_${slug}`
  if (!m.permisos.some((p) => p.clave === clave)) return true
  return (permisos ?? []).includes(clave)
}

// Módulos con pantalla que este usuario ve, en el orden del registro (sin el núcleo)
export function modulosVisibles(
  roles: readonly string[] | null,
  permisos: readonly string[] | null,
  activos: readonly string[],
): Modulo[] {
  return MODULOS.filter((m) => m.slug !== NUCLEO && m.ruta !== null && puedeVerModulo(m.slug, roles, permisos, activos))
}

// Solo los widgets de módulos activos; un id que ningún módulo declara se
// descarta (falla cerrado)
export function filtrarWidgets<T extends { id: string }>(items: readonly T[], activos: readonly string[]): T[] {
  const permitidos = new Set(widgetsActivos(activos))
  return items.filter((w) => permitidos.has(w.id))
}

export type GrupoPermisos = { label: string; keys: string[] }

// Columnas de la matriz de roles agrupadas por módulo activo, con los
// permisos que declara el registro. Lo del catálogo del shell que ningún
// módulo declara va en «Otros»; lo de un módulo inactivo no se muestra.
export function gruposPermisos(activos: readonly string[], catalogo: readonly string[]): GrupoPermisos[] {
  const grupos: GrupoPermisos[] = MODULOS.filter((m) => m.estado === 'disponible' && estaActivo(activos, m.slug) && m.permisos.length > 0).map(
    (m) => ({ label: m.nombre, keys: m.permisos.map((p) => p.clave) }),
  )
  const declarados = new Set(MODULOS.flatMap((m) => m.permisos.map((p) => p.clave)))
  const otros = catalogo.filter((k) => !declarados.has(k))
  if (otros.length) grupos.push({ label: 'Otros', keys: otros })
  return grupos
}

export function etiquetaPermiso(clave: string): string | undefined {
  for (const m of MODULOS) {
    const p = m.permisos.find((x) => x.clave === clave)
    if (p) return p.etiqueta
  }
  return undefined
}

// Módulo cuya ruta base contiene esta ruta del shell (sin el núcleo)
export function moduloDeRuta(pathname: string): Modulo | undefined {
  const primera = pathname.split('/').filter(Boolean)[0]
  if (!primera) return undefined
  return MODULOS.find((m) => m.slug !== NUCLEO && m.ruta === `/${primera.toLowerCase()}`)
}

import { describe, expect, it, vi } from 'vitest'
import { botonesConNombre, maxUnaPrimaria, renderEstatico, sinEmojis, unH1 } from '../../../test/render'
import { AjustesComprasVista } from '../admin/AjustesCompras'
import { ORDENES_VACIOS, RECEPCIONES_VACIAS } from '../lib/filtros'
import type { Impuesto, LineaOrden, LineaRecepcion, Orden, OrdenDeLista, Pendiente, ProductoDeLinea, Recepcion } from '../lib/tipos'
import { OrdenVista, ResumenEmitir, type DatosPaginaOrden } from '../paginas/Orden'
import { OrdenImprimibleVista } from '../paginas/OrdenImprimible'
import { OrdenesVista } from '../paginas/Ordenes'
import { OrdenesProveedorVista } from '../paginas/OrdenesProveedor'
import { RecepcionVista, type DatosPaginaRecepcion } from '../paginas/Recepcion'
import { RecepcionesVista } from '../paginas/Recepciones'

vi.mock('react-dom', async (original) => ({ ...(await original<typeof import('react-dom')>()), createPortal: (n: unknown) => n }))
vi.stubGlobal('document', { body: {} })

const nada = () => {}
const reglas = (html: string) => {
  unH1(html)
  maxUnaPrimaria(html)
  sinEmojis(html)
  botonesConNombre(html)
}

const unidades = [{ clave: 'und', nombre: 'Unidad', simbolo: null, decimales: 0, sistema: true, archivado_en: null }]
const clases = [
  { clave: 'iva19', nombre: 'IVA general', tipo: 'iva' as const, tratamiento: 'gravado' as const, porcentaje: 19, predeterminado: true, archivado_en: null },
]
const orden: Orden = {
  id: 'o1', estado: 'borrador', numero: null, fecha: '2026-12-09', fecha_entrega: null, tercero_id: 't1', tercero_nombre: 'Proveedor de prueba',
  tercero_tipo_documento: 'nit', tercero_numero_documento: '900123456', tercero_dv: 8, condicion_pago_dias: 30, referencia: null,
  notas: null, subtotal: null, subtotal_moneda: null, impuestos: null, impuestos_moneda: null, total: null, total_moneda: null,
  umbral_aprobacion: null, umbral_aprobacion_moneda: null, aprobacion: null, emitida_en: null, emitida_por: null, autores: null,
  aprobada_en: null, aprobada_por: null, devuelta_en: null, devuelta_por: null, devolucion_motivo: null, cerrada_en: null,
  cerrada_por: null, cierre_motivo: null, anulada_en: null, anulada_por: null, anulacion_motivo: null, updated_at: '2026-12-09T00:00:00Z',
}
const emitida: Orden = {
  ...orden, estado: 'aprobada', numero: 'OC-00001', subtotal: 1000, subtotal_moneda: 'COP', impuestos: 190, impuestos_moneda: 'COP',
  total: 1190, total_moneda: 'COP', aprobacion: 'automatica',
}
const linea: LineaOrden = {
  id: 'l1', orden_id: 'o1', orden: 1, producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba', unidad: 'und',
  factor: 1, cantidad: 10, cantidad_base: 10, precio_unitario: 100, precio_unitario_moneda: 'COP', subtotal: 1000, subtotal_moneda: 'COP',
  impuesto: 'iva19', porcentaje_impuesto: 19, cantidad_recibida_base: 0, notas: null, updated_at: '2026-12-09T00:00:00Z',
}
const impuesto: Impuesto = { impuesto: 'iva19', impuesto_nombre: 'IVA general', porcentaje: 19, base: 1000, valor: 190, moneda: 'COP' }
const pendiente: Pendiente = {
  orden_linea_id: 'l1', producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba', producto_tipo: 'bien',
  unidad: 'und', factor: 1, cantidad: 10, cantidad_base: 10, recibida_base: 0, en_borradores_base: 10, pendiente_base: 10, pendiente: 10,
  unidad_recibir: 'und', cantidad_recibir: 10,
}
const producto: ProductoDeLinea = { id: 'p1', codigo: 'A-100', nombre: 'Producto de prueba', unidad_base: 'und', impuesto: 'iva19', seguimiento: 'lote' }
const todo = { editar: true, aprobar: true, recibir: true }
const nadie = { editar: false, aprobar: false, recibir: false }

describe('Compras: lista de órdenes', () => {
  const fila: OrdenDeLista = { ...emitida, avance: 50 }
  const props = {
    total: 1, conteos: { total: 3, borradores: 1, porAprobar: 2, porRecibir: 0, recibidas: 0 }, filtros: ORDENES_VACIOS, busqueda: '',
    proveedores: [], alBuscar: nada, alFiltrar: nada, alLimpiar: nada, alReintentar: nada, alNueva: nada, alCargarMas: nada,
  }

  it('con edit_compras hay Nueva orden; los contadores en cero no se pintan', () => {
    const html = renderEstatico(<OrdenesVista {...props} ordenes={[fila]} puedeEditar puedeAprobar />)
    reglas(html)
    expect(html).toContain('Nueva orden')
    expect(html).toContain('OC-00001')
    expect(html).toContain('COP $ 1.190,00')
    expect(html).toContain('50 %')
    expect(html).toContain('1 orden<')
    expect(html).not.toContain('Recibidas')
  })

  it('sin edit_compras no hay Nueva orden', () => {
    expect(renderEstatico(<OrdenesVista {...props} ordenes={[fila]} puedeEditar={false} puedeAprobar={false} />)).not.toContain('Nueva orden')
  })

  it('cargando, vacío, vacío con filtros y error', () => {
    expect(renderEstatico(<OrdenesVista {...props} ordenes={null} puedeEditar puedeAprobar />)).toContain('skel')
    const vacio = renderEstatico(<OrdenesVista {...props} total={0} ordenes={[]} puedeEditar puedeAprobar />)
    reglas(vacio)
    expect(vacio).toContain('Todavía no hay órdenes de compra.')
    expect(renderEstatico(<OrdenesVista {...props} total={0} ordenes={[]} filtros={{ ...ORDENES_VACIOS, estado: 'anulada' }} puedeEditar puedeAprobar />)).toContain('Quitar filtros')
    expect(renderEstatico(<OrdenesVista {...props} total={0} ordenes={[]} error="No se pudo." puedeEditar puedeAprobar />)).toContain('Reintentar')
  })
})

describe('Compras: orden', () => {
  const props = {
    unidades, clases, bodegas: [], personas: [], moneda: 'COP', pestana: 'lineas' as const, alPestana: nada, alReintentar: nada, alEditar: nada,
    alBorrar: nada, alEmitir: nada, alDuplicar: nada, alAprobar: nada, alDevolver: nada, alAnular: nada, alRecibir: nada, alCerrar: nada,
    alNuevaLinea: nada, alEditarLinea: nada, alQuitarLinea: nada,
  }
  const datos = (o: Orden, pendientes: Pendiente[] = []): DatosPaginaOrden => ({
    orden: o, lineas: [linea], impuestos: [impuesto], pendientes, recepciones: [], productos: [producto], version: 'v1',
  })

  it('borrador con edit_compras: emitir, líneas editables, totales y sin Imprimir', () => {
    const html = renderEstatico(<OrdenVista {...props} datos={datos(orden)} puede={todo} />)
    reglas(html)
    for (const t of ['Emitir', 'Añadir línea', 'Borrar borrador', 'Duplicar', 'NIT 900.123.456-8', 'COP $ 1.190,00']) expect(html).toContain(t)
    expect(html).not.toContain('Imprimir')
  })

  it('sin edit_compras no hay Emitir ni edición', () => {
    const html = renderEstatico(<OrdenVista {...props} datos={datos(orden)} puede={nadie} />)
    reglas(html)
    for (const t of ['Emitir', 'Añadir línea', 'Borrar borrador', 'Duplicar', 'Quitar']) expect(html).not.toContain(t)
  })

  it('sin aprobar_compras no hay Aprobar ni Devolver', () => {
    const porAprobar = datos({ ...emitida, estado: 'por_aprobar', aprobacion: null })
    const con = renderEstatico(<OrdenVista {...props} datos={porAprobar} puede={todo} />)
    reglas(con)
    expect(con).toContain('Aprobar')
    expect(con).toContain('Devolver')
    const sin = renderEstatico(<OrdenVista {...props} datos={porAprobar} puede={{ ...todo, aprobar: false }} />)
    expect(sin).not.toContain('>Aprobar<')
    expect(sin).not.toContain('Devolver')
  })

  it('aprobada: pendiente por línea, y Recibir solo con recibir_compras', () => {
    const con = renderEstatico(<OrdenVista {...props} datos={datos(emitida, [pendiente])} puede={todo} />)
    reglas(con)
    for (const t of ['Recibir', 'Pendiente', 'Imprimir', 'IVA general · 19 %']) expect(con).toContain(t)
    expect(renderEstatico(<OrdenVista {...props} datos={datos(emitida, [pendiente])} puede={{ ...todo, recibir: false }} />)).not.toContain('>Recibir<')
  })

  it('cargando, no existe y error', () => {
    expect(renderEstatico(<OrdenVista {...props} datos={null} puede={todo} />)).toContain('skel')
    expect(renderEstatico(<OrdenVista {...props} datos={null} error="Esa orden no existe." puede={todo} />)).toContain('Volver a las órdenes')
    expect(renderEstatico(<OrdenVista {...props} datos={null} error="No se pudo." puede={todo} />)).toContain('Reintentar')
  })

  it('Emitir dice si quedará por aprobar', () => {
    expect(renderEstatico(<ResumenEmitir total="1190" umbral={1000} moneda="COP" />)).toContain('Por aprobar')
    expect(renderEstatico(<ResumenEmitir total="1190" umbral={null} moneda="COP" />)).toContain('Sin umbral')
  })
})

describe('Compras: vista imprimible', () => {
  const props = { empresa: 'Empresa de prueba', unidades, volver: '/compras/ordenes/o1', alImprimir: nada, alReintentar: nada }

  it('número, proveedor, líneas, desglose y totales', () => {
    const html = renderEstatico(<OrdenImprimibleVista {...props} datos={{ orden: emitida, lineas: [linea], impuestos: [impuesto] }} />)
    reglas(html)
    for (const t of ['Empresa de prueba', 'OC-00001', 'Proveedor de prueba', 'NIT 900.123.456-8', 'A-100', 'IVA general', 'COP $ 1.190,00', 'Imprimir']) {
      expect(html).toContain(t)
    }
    expect(html).not.toContain('Anulada')
  })

  it('una anulada lleva la marca y un borrador no se imprime', () => {
    expect(renderEstatico(<OrdenImprimibleVista {...props} datos={{ orden: { ...emitida, estado: 'anulada' }, lineas: [], impuestos: [] }} />)).toContain('Anulada')
    const borrador = renderEstatico(<OrdenImprimibleVista {...props} datos={{ orden, lineas: [linea], impuestos: [impuesto] }} />)
    reglas(borrador)
    expect(borrador).not.toContain('>Imprimir<')
  })
})

describe('Compras: recepciones', () => {
  const recepcion: Recepcion = {
    id: 'r1', orden_id: 'o1', estado: 'borrador', numero: null, fecha: '2026-12-09', bodega_id: null, referencia: null, notas: null,
    mueve_existencias: null, entrada_id: null, publicada_en: null, publicada_por: null, anulada_en: null, anulada_por: null,
    anulacion_motivo: null, updated_at: '2026-12-09T00:00:00Z',
  }
  const recibida: LineaRecepcion = {
    id: 'x1', recepcion_id: 'r1', orden_linea_id: 'l1', orden: 1, producto_id: 'p1', producto_codigo: 'A-100',
    producto_nombre: 'Producto de prueba', unidad: 'und', factor: 1, cantidad: 10, cantidad_base: 10, lote_codigo: null,
    lote_vencimiento: null, updated_at: '2026-12-09T00:00:00Z',
  }
  const datos: DatosPaginaRecepcion = { recepcion, orden: emitida, lineas: [recibida], pendientes: [pendiente], productos: [producto] }
  const bodegas = [{ id: 'b1', codigo: 'PRINCIPAL', nombre: 'Bodega principal', tipo: 'interna' as const, sistema: false, archivado_en: null }]
  const props = {
    unidades, bodegas, personas: [], alReintentar: nada, alEditar: nada, alBorrar: nada, alPublicar: nada, alAnular: nada,
    alNuevaLinea: nada, alEditarLinea: nada, alQuitarLinea: nada,
  }

  it('sin Existencias no hay bodega ni lote y se publica', () => {
    const html = renderEstatico(<RecepcionVista {...props} datos={datos} recibir existencias={false} verBodegas={false} conPermisosExistencias={false} />)
    reglas(html)
    expect(html).toContain('Publicar')
    expect(html).toContain('Recibir ahora')
    expect(html).not.toContain('Bodega')
    expect(html).not.toContain('Lote')
  })

  it('con Existencias: bodega, lote que falta y Publicar tras elegir bodega', () => {
    const html = renderEstatico(<RecepcionVista {...props} datos={datos} recibir existencias verBodegas conPermisosExistencias />)
    reglas(html)
    expect(html).toContain('Falta el lote')
    expect(html).toContain('Falta la bodega')
  })

  it('sin los permisos de Existencias no se ofrece Publicar y se dice por qué', () => {
    const html = renderEstatico(<RecepcionVista {...props} datos={datos} recibir existencias verBodegas={false} conPermisosExistencias={false} />)
    reglas(html)
    expect(html).not.toContain('>Publicar<')
    expect(html).toContain('Publicar existencias')
  })

  it('sin recibir_compras es de solo lectura', () => {
    const html = renderEstatico(<RecepcionVista {...props} datos={datos} recibir={false} existencias={false} verBodegas={false} conPermisosExistencias={false} />)
    reglas(html)
    for (const t of ['>Publicar<', 'Añadir línea', 'Borrar borrador', 'Quitar']) expect(html).not.toContain(t)
  })

  it('publicada: enlace a la entrada y Anular', () => {
    const publicada: DatosPaginaRecepcion = {
      ...datos,
      orden: { ...emitida, estado: 'recibida' },
      recepcion: { ...recepcion, estado: 'publicada', numero: 'RC-00001', bodega_id: 'b1', mueve_existencias: true, entrada_id: 'd1' },
    }
    const html = renderEstatico(<RecepcionVista {...props} datos={publicada} recibir existencias verBodegas conPermisosExistencias />)
    reglas(html)
    expect(html).toContain('href="/inventario/documentos/d1"')
    expect(html).toContain('Anular')
    expect(html).toContain('Bodega principal')
  })

  it('lista: cargando, vacía y con filas', () => {
    const lista = { total: 1, filtros: RECEPCIONES_VACIAS, busqueda: '', bodegas, conBodegas: false, alBuscar: nada, alFiltrar: nada, alLimpiar: nada, alReintentar: nada, alCargarMas: nada }
    expect(renderEstatico(<RecepcionesVista {...lista} recepciones={null} />)).toContain('skel')
    reglas(renderEstatico(<RecepcionesVista {...lista} total={0} recepciones={[]} />))
    const html = renderEstatico(<RecepcionesVista {...lista} recepciones={[{ ...recepcion, orden_numero: 'OC-00001', tercero_nombre: 'Proveedor de prueba' }]} />)
    reglas(html)
    expect(html).toContain('1 recepción<')
    expect(html).not.toContain('Bodega')
  })
})

describe('Compras: Administración', () => {
  const props = { moneda: 'COP', alEscribir: nada, alGuardar: nada, alReintentar: nada }

  it('umbral en la moneda base; Guardar solo con cambios', () => {
    const sinCambios = renderEstatico(<AjustesComprasVista {...props} texto="500000" cambiado={false} />)
    maxUnaPrimaria(sinCambios)
    sinEmojis(sinCambios)
    botonesConNombre(sinCambios)
    expect(sinCambios).toContain('Umbral de aprobación (COP)')
    expect(sinCambios).toContain('value="500000"')
    expect(sinCambios).toMatch(/<button[^>]*disabled=""[^>]*>Guardar</)
    expect(renderEstatico(<AjustesComprasVista {...props} texto="" cambiado />)).not.toMatch(/<button[^>]*disabled=""/)
  })

  it('cargando, error de lectura y error del campo', () => {
    expect(renderEstatico(<AjustesComprasVista {...props} texto={null} cambiado={false} />)).toContain('skel')
    expect(renderEstatico(<AjustesComprasVista {...props} texto={null} cambiado={false} error="No se pudo." />)).toContain('Reintentar')
    expect(renderEstatico(<AjustesComprasVista {...props} texto="x" cambiado errorCampo="Importe no válido." />)).toContain('Importe no válido.')
  })
})

describe('Compras: órdenes en la ficha del proveedor', () => {
  const props = { total: 1, alReintentar: nada, alCargarMas: nada }
  const fila: OrdenDeLista = { ...emitida, avance: 50 }

  it('cada orden enlaza a su ficha, con total, estado y recibido', () => {
    const html = renderEstatico(<OrdenesProveedorVista {...props} ordenes={[fila]} />)
    sinEmojis(html)
    botonesConNombre(html)
    for (const t of ['/compras/ordenes/o1', 'OC-00001', 'COP $ 1.190,00', 'Aprobada', '50 %', '1 orden<', 'com-tabla', 'com-tarjetas']) expect(html).toContain(t)
    expect(html).not.toContain('Cargar más')
  })

  it('plural y Cargar más cuando faltan', () => {
    const html = renderEstatico(<OrdenesProveedorVista {...props} total={60} ordenes={[fila]} />)
    expect(html).toContain('60 órdenes<')
    expect(html).toContain('Cargar más')
  })

  it('cargando, vacío y error', () => {
    expect(renderEstatico(<OrdenesProveedorVista {...props} ordenes={null} />)).toContain('skel')
    expect(renderEstatico(<OrdenesProveedorVista {...props} total={0} ordenes={[]} />)).toContain('Sin órdenes de compra.')
    expect(renderEstatico(<OrdenesProveedorVista {...props} total={0} ordenes={[]} error="No se pudo." />)).toContain('Reintentar')
  })
})

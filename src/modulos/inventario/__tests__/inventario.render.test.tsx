import { describe, expect, it, vi } from 'vitest'
import { botonesConNombre, maxUnaPrimaria, renderEstatico, sinEmojis, unH1 } from '../../../test/render'
import { AjustesExistenciasVista } from '../admin/AjustesExistencias'
import { resumenPublicacion } from '../lib/conteo'
import { DOCUMENTOS_VACIOS, KARDEX_VACIOS, LOTES_VACIOS, SALDOS_VACIOS } from '../lib/filtros'
import type { Bodega, CostoLinea, Documento, Linea, Movimiento, ProductoBasico, Saldo } from '../lib/tipos'
import { BodegasVista } from '../paginas/Bodegas'
import { DocumentoVista, ResumenPublicacion } from '../paginas/Documento'
import { DocumentosVista } from '../paginas/Documentos'
import { ImportarSaldosVista } from '../paginas/ImportarSaldos'
import { KardexVista, MovimientosVista, NivelesVista } from '../paginas/Kardex'
import { LotesVista } from '../paginas/Lotes'
import { SaldosVista } from '../paginas/Saldos'

vi.mock('react-dom', async (original) => ({ ...(await original<typeof import('react-dom')>()), createPortal: (n: unknown) => n }))
vi.stubGlobal('document', { body: {} })

const nada = () => {}
const nadaAsync = async () => {}
const reglas = (html: string, h1 = true) => {
  if (h1) unH1(html)
  maxUnaPrimaria(html)
  sinEmojis(html)
  botonesConNombre(html)
}

const unidades = [{ clave: 'und', nombre: 'Unidad', simbolo: null, decimales: 0, sistema: true, archivado_en: null }]
const bodegas: Bodega[] = [{ id: 'b1', codigo: 'PRINCIPAL', nombre: 'Bodega principal', tipo: 'interna', sistema: false, archivado_en: null }]
const saldo: Saldo = {
  producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba', unidad_base: 'und', bodega_id: 'b1',
  bodega_codigo: 'PRINCIPAL', bodega_nombre: 'Bodega principal', lote_id: 'l1', lote_codigo: 'L-1', vencimiento: '2027-01-01', cantidad: 3,
  minimo: 5, maximo: null, nivel: 'bajo', costo_promedio: 100, valor: 300, moneda: 'COP', total: 1,
}
const documento: Documento = {
  id: 'd1', tipo: 'entrada', estado: 'borrador', numero: null, fecha: '2026-12-07', bodega_id: 'b1', bodega_destino_id: null,
  referencia: null, notas: null, publicado_en: null, publicado_por: null, anulado_en: null, anulado_por: null, anulacion_motivo: null,
  origen: 'manual', origen_id: null, updated_at: '2026-12-07T00:00:00Z',
}
const linea: Linea = {
  id: 'x1', documento_id: 'd1', orden: 1, producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba',
  unidad: 'und', factor: 1, cantidad: 10, cantidad_base: 10, lote_codigo: null, lote_vencimiento: null, cantidad_sistema: null,
  contada: true, updated_at: '2026-12-07T00:00:00Z',
}
const producto: ProductoBasico = { id: 'p1', codigo: 'A-100', nombre: 'Producto de prueba', unidad_base: 'und', seguimiento: 'ninguno' }
const costo: CostoLinea = { linea_id: 'x1', costo_unitario: 1500, costo_unitario_moneda: 'COP', producto_id: 'p1', unidad: 'und' }

describe('Existencias: saldos', () => {
  const props = {
    total: 1, filtros: SALDOS_VACIOS, busqueda: '', bodegas, categorias: [], unidades, alBuscar: nada, alFiltrar: nada, alLimpiar: nada,
    alReintentar: nada, alNuevo: nada, alImportar: nada, alExportar: nada, alCargarMas: nada,
  }

  it('con edit_inventario y ver_costos: acciones, marca de nivel y costos', () => {
    const html = renderEstatico(<SaldosVista {...props} saldos={[saldo]} puedeEditar verCostos />)
    reglas(html)
    expect(html).toContain('Nuevo documento')
    expect(html).toContain('Importar saldos iniciales')
    expect(html).toContain('Bajo el mínimo')
    expect(html).toContain('Costo promedio')
    expect(html).toContain('COP $ 300')
    expect(html).toContain('href="/inventario/productos/p1?bodega=b1"')
  })

  it('sin edit_inventario no hay Nuevo documento; sin ver_costos no hay columnas de costo', () => {
    const html = renderEstatico(<SaldosVista {...props} saldos={[saldo]} puedeEditar={false} verCostos={false} />)
    reglas(html)
    expect(html).not.toContain('Nuevo documento')
    expect(html).not.toContain('Importar saldos')
    expect(html).toContain('Exportar')
    expect(html).not.toContain('Costo promedio')
    expect(html).not.toContain('COP $ 300')
  })

  it('cargando, vacío, vacío con filtros y error', () => {
    expect(renderEstatico(<SaldosVista {...props} saldos={null} puedeEditar verCostos />)).toContain('skel')
    const vacio = renderEstatico(<SaldosVista {...props} total={0} saldos={[]} puedeEditar verCostos />)
    reglas(vacio)
    expect(vacio).toContain('Todavía no hay existencias.')
    const filtrado = renderEstatico(<SaldosVista {...props} total={0} saldos={[]} filtros={{ ...SALDOS_VACIOS, nivel: 'bajo' }} puedeEditar verCostos />)
    expect(filtrado).toContain('Quitar filtros')
    expect(renderEstatico(<SaldosVista {...props} total={0} saldos={[]} error="No se pudo." puedeEditar verCostos />)).toContain('Reintentar')
  })
})

describe('Existencias: documentos', () => {
  const lista = { total: 1, filtros: DOCUMENTOS_VACIOS, busqueda: '', bodegas, alBuscar: nada, alFiltrar: nada, alLimpiar: nada, alReintentar: nada, alNuevo: nada, alCargarMas: nada }
  const detalle = {
    productos: [producto], bodegas, unidades, personas: [], alReintentar: nada, alEditar: nada, alBorrar: nada, alPublicar: nada, alAnular: nada,
    alNuevaLinea: nada, alEditarLinea: nada, alQuitarLinea: nada, alContar: nada, alAnadirConSaldo: nada, alActualizarSaldos: nada,
  }

  it('la lista abre cada documento con un enlace; sin edit_inventario no hay Nuevo documento', () => {
    const html = renderEstatico(<DocumentosVista {...lista} documentos={[{ ...documento, lineas: 2 }]} puedeEditar />)
    reglas(html)
    expect(html).toContain('href="/inventario/documentos/d1"')
    expect(html).toContain('Borrador')
    const lectura = renderEstatico(<DocumentosVista {...lista} documentos={[{ ...documento, lineas: 2 }]} puedeEditar={false} />)
    expect(lectura).not.toContain('Nuevo documento')
    expect(renderEstatico(<DocumentosVista {...lista} documentos={null} puedeEditar />)).toContain('skel')
    expect(renderEstatico(<DocumentosVista {...lista} total={0} documentos={[]} puedeEditar />)).toContain('Todavía no hay documentos.')
  })

  it('borrador con todos los permisos: Publicar, Borrar, líneas editables y costo', () => {
    const html = renderEstatico(<DocumentoVista {...detalle} documento={documento} lineas={[linea]} costos={[costo]} puedeEditar puedePublicar verCostos />)
    reglas(html)
    expect(html).toContain('Publicar')
    expect(html).toContain('Borrar borrador')
    expect(html).toContain('Añadir línea')
    expect(html).toContain('COP $ 1.500')
  })

  it('sin publicar_inventario no hay Publicar ni Anular; sin ver_costos no hay costo', () => {
    const borrador = renderEstatico(<DocumentoVista {...detalle} documento={documento} lineas={[linea]} costos={[costo]} puedeEditar puedePublicar={false} verCostos={false} />)
    reglas(borrador)
    expect(borrador).not.toContain('Publicar')
    expect(borrador).not.toContain('Costo unitario')
    const publicado = renderEstatico(
      <DocumentoVista {...detalle} documento={{ ...documento, estado: 'publicado', numero: 'EN-00001' }} lineas={[linea]} costos={[]} puedeEditar puedePublicar={false} verCostos={false} />,
    )
    expect(publicado).not.toMatch(/>Anular<|>Publicar<|>Editar<|>Quitar<|Añadir línea/)
    const anulable = renderEstatico(
      <DocumentoVista {...detalle} documento={{ ...documento, estado: 'publicado', numero: 'EN-00001' }} lineas={[linea]} costos={[]} puedeEditar={false} puedePublicar verCostos={false} />,
    )
    reglas(anulable)
    expect(anulable).toContain('Anular')
    expect(anulable).toContain('href="/inventario/productos/p1"')
  })

  it('una entrada nacida en Compras no ofrece Anular y enlaza a su recepción solo para quien ve Compras', () => {
    const deCompras = { ...documento, estado: 'publicado' as const, numero: 'EN-00002', origen: 'compras' as const, origen_id: 'r1' }
    const conCompras = renderEstatico(
      <DocumentoVista {...detalle} documento={deCompras} lineas={[linea]} costos={[]} puedeEditar puedePublicar verCostos={false} verCompras />,
    )
    reglas(conCompras)
    expect(conCompras).not.toMatch(/>Anular</)
    expect(conCompras).toContain('href="/compras/recepciones/r1"')
    expect(conCompras).toContain('Ver recepción')
    const sinCompras = renderEstatico(
      <DocumentoVista {...detalle} documento={deCompras} lineas={[linea]} costos={[]} puedeEditar puedePublicar verCostos={false} />,
    )
    expect(sinCompras).not.toMatch(/>Anular<|Ver recepción/)
  })

  it('un costo de otra unidad se marca para revisar', () => {
    const html = renderEstatico(
      <DocumentoVista {...detalle} documento={documento} lineas={[linea]} costos={[{ ...costo, unidad: 'caja' }]} puedeEditar puedePublicar verCostos />,
    )
    expect(html).toContain('Revisar costo')
  })

  it('un conteo con líneas pendientes muestra Contada vacía y Publicar deshabilitado', () => {
    const pendiente = { ...linea, cantidad: 0, cantidad_base: 0, cantidad_sistema: 10, contada: false }
    const html = renderEstatico(
      <DocumentoVista {...detalle} documento={{ ...documento, tipo: 'conteo' }} lineas={[pendiente]} costos={[]} puedeEditar puedePublicar verCostos={false} />,
    )
    reglas(html)
    expect(html).toMatch(/aria-label="Contada de A-100"[^>]*value=""/)
    expect(html).toContain('Pendiente')
    expect(html).toContain('1 sin contar')
    expect(html).toMatch(/disabled=""[^>]*>Publicar</)
    expect(html).toContain('Añadir productos con saldo')
    expect(html).toContain('Actualizar saldos del conteo')
  })

  it('la confirmación resume las cantidades por producto', () => {
    const html = renderEstatico(
      <ResumenPublicacion documento={documento} resumen={resumenPublicacion('entrada', [linea])} productos={[producto]} unidades={unidades} />,
    )
    expect(html).toContain('A-100 · Producto de prueba')
    expect(html).toContain('10 und')
  })

  it('cargando y documento que no existe', () => {
    const cargando = renderEstatico(<DocumentoVista {...detalle} documento={null} lineas={null} costos={[]} puedeEditar puedePublicar verCostos />)
    reglas(cargando)
    expect(cargando).toContain('skel')
    const no = renderEstatico(<DocumentoVista {...detalle} documento={null} error="Ese documento no existe." lineas={null} costos={[]} puedeEditar puedePublicar verCostos />)
    expect(no).toContain('Volver a documentos')
  })
})

describe('Existencias: kardex, bodegas, lotes, importación y ajustes', () => {
  const movimiento: Movimiento = {
    movimiento_id: 1, fecha: '2026-12-01', documento_id: 'd1', documento_tipo: 'entrada', documento_numero: 'EN-00001', desde_codigo: 'PROVEEDOR',
    hacia_codigo: 'PRINCIPAL', lote_codigo: null, entra: 10, sale: null, cantidad_acumulada: 10, revierte_id: 5, costo_unitario: 100,
    valor: 1000, costo_promedio_despues: 100, moneda: 'COP',
  }
  const movs = { filtros: KARDEX_VACIOS, bodegas, decimales: 0, hayMas: false, alFiltrar: nada, alLimpiar: nada, alReintentar: nada, alCargarMas: nada }

  it('kardex: cifras y movimientos; el costo solo con ver_costos', () => {
    const cabecera = {
      producto, cantidad: '10', costo: { valor: 1000, valor_moneda: 'COP', costo_promedio: 100, costo_promedio_moneda: 'COP' }, unidades,
      activa: 'movimientos' as const, alCambiar: nada, alExportar: nada, alReintentar: nada,
    }
    const con = renderEstatico(
      <KardexVista {...cabecera} verCostos>
        <MovimientosVista {...movs} movimientos={[movimiento]} verCostos />
      </KardexVista>,
    )
    reglas(con)
    expect(con).toContain('Costo promedio COP $ 100')
    expect(con).toContain('Reverso')
    expect(con).toContain('Proveedores')
    const sin = renderEstatico(
      <KardexVista {...cabecera} verCostos={false}>
        <MovimientosVista {...movs} movimientos={[movimiento]} verCostos={false} />
      </KardexVista>,
    )
    expect(sin).not.toContain('Costo')
    expect(sin).not.toContain('COP')
    expect(renderEstatico(<MovimientosVista {...movs} movimientos={[]} verCostos />)).toContain('El producto no tiene movimientos.')
  })

  it('niveles: editables solo con edit_inventario', () => {
    const base = { bodegas, niveles: [{ producto_id: 'p1', bodega_id: 'b1', minimo: 5, maximo: null }], unidad: 'und', alGuardar: nadaAsync, alReintentar: nada }
    expect(renderEstatico(<NivelesVista {...base} puedeEditar />)).toContain('value="5"')
    expect(renderEstatico(<NivelesVista {...base} puedeEditar={false} />)).not.toContain('<input')
  })

  it('bodegas: acciones solo con edit_inventario', () => {
    const base = { bodegas, conteo: new Map([['b1', 3]]), archivadas: false, alFiltrar: nada, alReintentar: nada, alNueva: nada, alRenombrar: nada, alArchivar: nada }
    const html = renderEstatico(<BodegasVista {...base} puedeEditar />)
    reglas(html)
    expect(html).toContain('Nueva bodega')
    expect(html).toContain('Renombrar')
    const lectura = renderEstatico(<BodegasVista {...base} puedeEditar={false} />)
    expect(lectura).not.toMatch(/Nueva bodega|Renombrar|>Archivar</)
  })

  it('lotes: marca el vencido y edita solo con edit_inventario', () => {
    const base = {
      visibles: 100, filtros: LOTES_VACIOS, busqueda: '', bodegas, unidades, hoy: '2027-02-01', alBuscar: nada, alFiltrar: nada,
      alLimpiar: nada, alReintentar: nada, alEditar: nada, alCargarMas: nada,
    }
    const html = renderEstatico(<LotesVista {...base} filas={[saldo]} puedeEditar />)
    reglas(html)
    expect(html).toContain('Vencido')
    expect(html).toContain('Editar vencimiento')
    expect(renderEstatico(<LotesVista {...base} filas={[saldo]} puedeEditar={false} />)).not.toContain('Editar vencimiento')
    expect(renderEstatico(<LotesVista {...base} filas={[]} puedeEditar />)).toContain('Todavía no hay lotes')
  })

  it('importación: archivo y vista previa', () => {
    const base = {
      bodegas, bodega: 'b1', separador: ',' as const, alBodega: nada, alSeparador: nada, alArchivo: nada, alPlantilla: nada,
      alEscribir: nada, alDetener: nada, alReporte: nada, alCerrar: nada,
    }
    const archivo = renderEstatico(<ImportarSaldosVista {...base} estado={{ fase: 'archivo', error: null, leyendo: false }} />)
    reglas(archivo, false)
    expect(archivo).toContain('Descargar plantilla')
    const vista = renderEstatico(
      <ImportarSaldosVista
        {...base}
        estado={{
          fase: 'vista', mapeo: { error: null, filas: [], omitidas: 0 }, documentos: 1,
          previa: [{ fila: 2, accion: 'crear', errores: [] }, { fila: 3, accion: 'error', errores: ['Falta la cantidad'] }],
        }}
      />,
    )
    reglas(vista, false)
    expect(vista).toContain('Importar 1 líneas')
    expect(vista).toContain('Fila 3: Falta la cantidad')
  })

  it('ajustes: la casilla de existencias negativas', () => {
    const html = renderEstatico(<AjustesExistenciasVista negativas={false} alCambiar={nada} alReintentar={nada} />)
    sinEmojis(html)
    expect(html).toContain('Permitir existencias negativas')
  })
})

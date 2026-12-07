// Exportación CSV de saldos y kardex (docs/modulos/inventario.md, 7.7):
// paginación sobre las funciones de búsqueda y filas con coma decimal.

import { aTextoComa } from '../../productos/lib/numeros'
import { ListaCambiada } from './errores'
import { nombreTipoDocumento, nombreUbicacion, type Movimiento, type Saldo } from './tipos'

export const PAGINA_EXPORTAR = 200
export const TOPE_EXPORTAR = 20000

/** Más de TOPE_EXPORTAR filas con estos filtros. */
export class DemasiadasFilas extends Error {
  constructor() {
    super('demasiadas')
    this.name = 'DemasiadasFilas'
  }
}

const claveSaldo = (s: Saldo) => `${s.producto_id}|${s.bodega_id}|${s.lote_id ?? ''}`

/**
 * Recorre inventario_saldos_buscar de PAGINA_EXPORTAR en PAGINA_EXPORTAR. Si
 * el total cambia entre páginas, faltan filas o se repiten, se detiene.
 */
export async function todosLosSaldos(leer: (desde: number) => Promise<Saldo[]>): Promise<Saldo[]> {
  const salida: Saldo[] = []
  let total = 0
  for (let desde = 0; ; desde += PAGINA_EXPORTAR) {
    const filas = await leer(desde)
    if (filas.length === 0) break
    const t = Number(filas[0].total)
    if (t > TOPE_EXPORTAR) throw new DemasiadasFilas()
    if (desde > 0 && t !== total) throw new ListaCambiada()
    total = t
    salida.push(...filas)
    if (filas.length < PAGINA_EXPORTAR || desde + PAGINA_EXPORTAR >= total) break
  }
  if (salida.length !== total || new Set(salida.map(claveSaldo)).size !== total) throw new ListaCambiada()
  return salida
}

/**
 * Recorre inventario_kardex con el último id de cada página, hasta una vacía:
 * así no depende del tope de página que ponga la función.
 */
export async function todosLosMovimientos(leer: (despues: number | null) => Promise<Movimiento[]>): Promise<Movimiento[]> {
  const salida: Movimiento[] = []
  let despues: number | null = null
  for (;;) {
    const filas: Movimiento[] = await leer(despues)
    salida.push(...filas)
    if (salida.length > TOPE_EXPORTAR) throw new DemasiadasFilas()
    if (filas.length === 0) return salida
    despues = filas[filas.length - 1].movimiento_id
  }
}

export function filasSaldos(saldos: Saldo[], verCostos: boolean): string[][] {
  const costos = (xs: string[]) => (verCostos ? xs : [])
  return [
    ['Código', 'Producto', 'Bodega', 'Lote', 'Vence', 'Cantidad', 'Unidad', ...costos(['Costo promedio', 'Valor', 'Moneda'])],
    ...saldos.map((s) => [
      s.producto_codigo,
      s.producto_nombre,
      s.bodega_codigo,
      s.lote_codigo ?? '',
      s.vencimiento ?? '',
      aTextoComa(s.cantidad),
      s.unidad_base,
      ...costos([aTextoComa(s.costo_promedio), aTextoComa(s.valor), s.costo_promedio === null ? '' : s.moneda ?? '']),
    ]),
  ]
}

export function filasKardex(movimientos: Movimiento[], verCostos: boolean): string[][] {
  const costos = (xs: string[]) => (verCostos ? xs : [])
  return [
    [
      'Fecha', 'Documento', 'Tipo', 'Desde', 'Hacia', 'Lote', 'Entra', 'Sale', 'Saldo', 'Reverso',
      ...costos(['Costo unitario', 'Valor', 'Costo promedio', 'Moneda']),
    ],
    ...movimientos.map((m) => [
      m.fecha,
      m.documento_numero ?? '',
      nombreTipoDocumento(m.documento_tipo),
      nombreUbicacion(m.desde_codigo),
      nombreUbicacion(m.hacia_codigo),
      m.lote_codigo ?? '',
      aTextoComa(m.entra),
      aTextoComa(m.sale),
      aTextoComa(m.cantidad_acumulada),
      m.revierte_id === null ? '' : 'sí',
      ...costos([aTextoComa(m.costo_unitario), aTextoComa(m.valor), aTextoComa(m.costo_promedio_despues), m.moneda ?? '']),
    ]),
  ]
}

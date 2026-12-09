// Lo pedido, lo recibido y lo pendiente (docs/modulos/compras.md, 4.5 y 8.3).
// La base calcula y bloquea; aquí se muestra y se avisa antes de publicar.

import { aMicro, deMicro } from '../../inventario/lib/cantidades'
import { dividir } from './totales'
import type { LineaRecepcion, Numero, Pendiente } from './tipos'

/**
 * Una cantidad en unidad base, en la unidad de la línea de la orden si allí es
 * exacta (con los decimales de esa unidad); si no, en la base.
 */
export function enUnidadDeLinea(
  base: Numero,
  linea: { unidad: string; factor: Numero },
  decimales: number,
  unidadBase: string,
): { cantidad: string; unidad: string } {
  const b = aMicro(base)
  const f = aMicro(linea.factor)
  if (f > 0n) {
    const paso = 10n ** BigInt(6 - Math.min(6, Math.max(0, decimales)))
    const enLinea = dividir(dividir(b * 1_000_000n, f), paso) * paso
    if (dividir(enLinea * f, 1_000_000n) === b) return { cantidad: deMicro(enLinea), unidad: linea.unidad }
  }
  return { cantidad: deMicro(b), unidad: unidadBase }
}

export type PropuestaLinea = { orden_linea_id: string; orden: number; unidad: string; cantidad: string }

/** Las líneas con que nace una recepción: lo pendiente de cada línea de la orden. */
export function lineasParaRecibir(pendientes: Pendiente[]): PropuestaLinea[] {
  return pendientes
    .filter((p) => aMicro(p.pendiente_base) > 0n)
    .map((p, i) => ({ orden_linea_id: p.orden_linea_id, orden: i + 1, unidad: p.unidad_recibir, cantidad: deMicro(aMicro(p.cantidad_recibir)) }))
}

export const hayPendiente = (pendientes: Pendiente[]) => pendientes.some((p) => aMicro(p.pendiente_base) > 0n)

type Cantidad = Pick<LineaRecepcion, 'orden_linea_id' | 'cantidad_base'>

/** Suma en unidad base de las líneas de esta recepción para una línea de la orden. */
export function enEstaRecepcion(lineas: Cantidad[], ordenLinea: string): string {
  return deMicro(lineas.filter((l) => l.orden_linea_id === ordenLinea).reduce((s, l) => s + aMicro(l.cantidad_base), 0n))
}

/** compras_pendiente cuenta todos los borradores, este incluido: se descuenta. */
export function enOtrosBorradores(p: Pendiente, lineas: Cantidad[]): string {
  const resto = aMicro(p.en_borradores_base) - aMicro(enEstaRecepcion(lineas, p.orden_linea_id))
  return deMicro(resto > 0n ? resto : 0n)
}

/** Líneas de la orden de las que esta recepción recibiría más de lo pendiente. */
export function excedidas(lineas: Cantidad[], pendientes: Pendiente[]): Set<string> {
  return new Set(
    pendientes
      .filter((p) => aMicro(enEstaRecepcion(lineas, p.orden_linea_id)) > aMicro(p.pendiente_base))
      .map((p) => p.orden_linea_id),
  )
}

export type FilaRecibida = { producto_id: string; codigo: string; nombre: string; tipo: 'bien' | 'servicio'; cantidad_base: string }

/** Lo que la recepción recibe por producto, en unidad base. */
export function porProducto(lineas: LineaRecepcion[], pendientes: Pendiente[]): FilaRecibida[] {
  const filas = new Map<string, FilaRecibida>()
  for (const l of lineas) {
    const fila = filas.get(l.producto_id) ?? {
      producto_id: l.producto_id,
      codigo: l.producto_codigo,
      nombre: l.producto_nombre,
      tipo: pendientes.find((p) => p.producto_id === l.producto_id)?.producto_tipo ?? 'bien',
      cantidad_base: '0',
    }
    fila.cantidad_base = deMicro(aMicro(fila.cantidad_base) + aMicro(l.cantidad_base))
    filas.set(l.producto_id, fila)
  }
  return [...filas.values()]
}

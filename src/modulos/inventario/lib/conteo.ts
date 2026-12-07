// Ajuste por conteo (docs/modulos/inventario.md, 1.4.6): las líneas del mismo
// producto y lote se suman, como en inventario_aplicar, y hay una sola
// diferencia contra el saldo del sistema por cada clave.

import { aMicro, deMicro } from './cantidades'
import { TOPE_LINEAS, type Linea, type Saldo, type TipoDocumento } from './tipos'

export type GrupoConteo = {
  clave: string
  producto_id: string
  lote: string | null
  sistema: string
  // null mientras alguna línea del grupo esté sin contar
  contado: string | null
  diferencia: string | null
  // En el orden (orden, id) de la base
  lineas: string[]
}

export const claveConteo = (l: Pick<Linea, 'producto_id' | 'lote_codigo'>) => `${l.producto_id}|${l.lote_codigo ?? ''}`

export const enOrden = <T extends Pick<Linea, 'orden' | 'id'>>(lineas: T[]): T[] =>
  [...lineas].sort((a, b) => a.orden - b.orden || a.id.localeCompare(b.id))

export function agruparConteo(lineas: Linea[]): GrupoConteo[] {
  const grupos = new Map<string, Linea[]>()
  for (const l of enOrden(lineas)) grupos.set(claveConteo(l), [...(grupos.get(claveConteo(l)) ?? []), l])
  return [...grupos].map(([clave, ls]) => {
    const sistema = aMicro(ls[0].cantidad_sistema)
    const contado = ls.every((l) => l.contada) ? ls.reduce((s, l) => s + aMicro(l.cantidad_base), 0n) : null
    return {
      clave,
      producto_id: ls[0].producto_id,
      lote: ls[0].lote_codigo,
      sistema: deMicro(sistema),
      contado: contado === null ? null : deMicro(contado),
      diferencia: contado === null ? null : deMicro(contado - sistema),
      lineas: ls.map((l) => l.id),
    }
  })
}

export const pendientes = (lineas: Pick<Linea, 'contada'>[]): number => lineas.filter((l) => !l.contada).length

/**
 * «Añadir productos con saldo»: una línea pendiente por cada saldo distinto de
 * cero que el conteo no tenga todavía, hasta completar el tope. `fuera` son
 * las que no caben.
 */
export function lineasConSaldo(documento: string, saldos: Saldo[], lineas: Linea[], tope = TOPE_LINEAS) {
  const hay = new Set(lineas.map(claveConteo))
  const faltan = saldos.filter((s) => aMicro(s.cantidad) !== 0n && !hay.has(claveConteo(s)))
  const orden = Math.max(0, ...lineas.map((l) => l.orden))
  const nuevas = faltan.slice(0, Math.max(0, tope - lineas.length)).map((s, i) => ({
    documento_id: documento,
    orden: orden + 1 + i,
    producto_id: s.producto_id,
    unidad: s.unidad_base,
    cantidad: '0',
    lote_codigo: s.lote_codigo,
    lote_vencimiento: null,
    contada: false,
  }))
  return { nuevas, fuera: faltan.length - nuevas.length }
}

export type FilaResumen ={ producto_id: string; codigo: string; nombre: string; cantidad: string }

/**
 * Lo que va a mover el documento, por producto y en unidad base: la suma de
 * sus líneas o, en un conteo, la diferencia con signo.
 */
export function resumenPublicacion(tipo: TipoDocumento, lineas: Linea[]): FilaResumen[] {
  const total = new Map<string, bigint>()
  const anotar = (id: string, v: bigint) => total.set(id, (total.get(id) ?? 0n) + v)
  if (tipo === 'conteo') for (const g of agruparConteo(lineas)) anotar(g.producto_id, aMicro(g.diferencia))
  else for (const l of lineas) anotar(l.producto_id, aMicro(l.cantidad_base))
  return [...total]
    .map(([id, v]) => {
      const l = lineas.find((x) => x.producto_id === id)!
      return { producto_id: id, codigo: l.producto_codigo, nombre: l.producto_nombre, cantidad: deMicro(v) }
    })
    .sort((a, b) => a.codigo.localeCompare(b.codigo))
}

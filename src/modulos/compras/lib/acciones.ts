// Qué botones se ofrecen según el estado y los permisos
// (docs/modulos/compras.md, 4.2, 4.4 y 8). La base lo hace cumplir igual.

import type { EstadoOrden, EstadoRecepcion } from './tipos'

export type Permisos = { editar: boolean; aprobar: boolean; recibir: boolean }

export function accionesOrden(estado: EstadoOrden, puede: Permisos, o: { conRecepcionPublicada: boolean; conPendiente: boolean }) {
  const borrador = estado === 'borrador'
  const recibe = estado === 'aprobada' || estado === 'recibida_parcial'
  return {
    editar: borrador && puede.editar,
    emitir: borrador && puede.editar,
    borrar: borrador && puede.editar,
    duplicar: puede.editar,
    aprobar: estado === 'por_aprobar' && puede.aprobar,
    devolver: estado === 'por_aprobar' && puede.aprobar,
    anular: (estado === 'por_aprobar' || (estado === 'aprobada' && !o.conRecepcionPublicada)) && puede.editar,
    recibir: recibe && puede.recibir && o.conPendiente,
    cerrar: (estado === 'recibida_parcial' || estado === 'recibida') && puede.editar,
    imprimir: !borrador,
  }
}

/** Quien mira es autor de la orden: aprobarla sería una autoaprobación. */
export function esAutoaprobacion(autores: string[] | null, usuario: string | undefined): boolean {
  return !!usuario && !!autores?.includes(usuario)
}

export type ContextoRecepcion = {
  recibir: boolean
  // La recepción mueve (borrador) o movió (publicada) existencias
  mueve: boolean
  // app_inventario y publicar_inventario
  conPermisosExistencias: boolean
  estadoOrden: EstadoOrden | null
}

export function accionesRecepcion(estado: EstadoRecepcion, c: ContextoRecepcion) {
  const borrador = estado === 'borrador' && c.recibir
  const ordenRecibe = c.estadoOrden === 'aprobada' || c.estadoOrden === 'recibida_parcial'
  const ordenAnula = c.estadoOrden === 'recibida' || c.estadoOrden === 'recibida_parcial'
  const sinExistencias = c.mueve && !c.conPermisosExistencias
  return {
    editar: borrador,
    borrar: borrador,
    publicar: borrador && ordenRecibe && !sinExistencias,
    anular: estado === 'publicada' && c.recibir && ordenAnula && !sinExistencias,
    // Tendría la acción, pero le faltan los permisos de Existencias
    faltanPermisos: sinExistencias && c.recibir && ((estado === 'borrador' && ordenRecibe) || (estado === 'publicada' && ordenAnula)),
  }
}

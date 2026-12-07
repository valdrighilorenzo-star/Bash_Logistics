import type { TipoDocumento } from '../../../lib/documento'

// Filas de 25-terceros.sql tal como las entrega la API

export type Naturaleza = 'natural' | 'juridica'
export type NombreRol = 'cliente' | 'proveedor'

export const NATURALEZAS: { valor: Naturaleza; label: string }[] = [
  { valor: 'natural', label: 'Persona natural' },
  { valor: 'juridica', label: 'Persona jurídica' },
]

export const ROLES: { valor: NombreRol; label: string }[] = [
  { valor: 'cliente', label: 'Cliente' },
  { valor: 'proveedor', label: 'Proveedor' },
]

export const nombreRol = (r: string) => ROLES.find((x) => x.valor === r)?.label ?? r
export const nombreNaturaleza = (n: string) => NATURALEZAS.find((x) => x.valor === n)?.label ?? n

export type Tercero = {
  id: string
  naturaleza: Naturaleza
  tipo_documento: TipoDocumento
  numero_documento: string
  digito_verificacion: number | null
  razon_social: string | null
  nombres: string | null
  apellidos: string | null
  nombre_comercial: string | null
  nombre: string
  responsable_iva: boolean | null
  regimen_simple: boolean
  gran_contribuyente: boolean
  autorretenedor: boolean
  email: string | null
  telefono: string | null
  direccion: string | null
  municipio: string | null
  codigo_municipio: string | null
  pais: string
  notas: string | null
  archivado_en: string | null
  created_by: string | null
  updated_by: string | null
  created_at: string
  updated_at: string
}

export type TerceroConRoles = Tercero & { roles: NombreRol[] }

export type Rol = {
  tercero_id: string
  rol: NombreRol
  condicion_pago_dias: number | null
  moneda: string | null
  updated_at: string
}

export type TerceroExportado = Tercero & { roles: Pick<Rol, 'rol' | 'condicion_pago_dias' | 'moneda'>[] }

export type Contacto = {
  id: string
  tercero_id: string
  nombre: string
  cargo: string | null
  email: string | null
  telefono: string | null
  notas: string | null
  updated_at: string
}

export type Cambio = {
  id: number
  entidad: 'tercero' | 'rol' | 'contacto' | 'vinculo'
  entidad_id: string
  operacion: 'insert' | 'update' | 'delete'
  campos: string[]
  antes: Record<string, unknown> | null
  despues: Record<string, unknown> | null
  autor_id: string | null
  created_at: string
}

import { TIPOS_DOCUMENTO } from '../../../lib/documento'
import { COLUMNAS, ENCABEZADOS, PREFIJO_EJEMPLO, type Columna } from './importador'
import type { TerceroExportado } from './tipos'

// CSV de la lista filtrada, reimportable entero: las columnas de la plantilla
// en el mismo orden.

export const encabezados = (): string[] => COLUMNAS.map((c) => ENCABEZADOS[c])

const siNo = (b: boolean) => (b ? 'sí' : 'no')

export function filaExportada(t: TerceroExportado): string[] {
  const cliente = t.roles.find((r) => r.rol === 'cliente')
  const proveedor = t.roles.find((r) => r.rol === 'proveedor')
  const v: Record<Columna, string> = {
    naturaleza: t.naturaleza === 'juridica' ? 'jurídica' : 'natural',
    tipo_documento: TIPOS_DOCUMENTO.find((x) => x.clave === t.tipo_documento)?.sigla ?? t.tipo_documento,
    numero_documento: t.numero_documento,
    digito_verificacion: t.digito_verificacion === null ? '' : String(t.digito_verificacion),
    razon_social: t.razon_social ?? '',
    nombres: t.nombres ?? '',
    apellidos: t.apellidos ?? '',
    nombre_comercial: t.nombre_comercial ?? '',
    email: t.email ?? '',
    telefono: t.telefono ?? '',
    direccion: t.direccion ?? '',
    municipio: t.municipio ?? '',
    codigo_municipio: t.codigo_municipio ?? '',
    pais: t.pais,
    responsable_iva: t.responsable_iva === null ? '' : siNo(t.responsable_iva),
    regimen_simple: siNo(t.regimen_simple),
    gran_contribuyente: siNo(t.gran_contribuyente),
    autorretenedor: siNo(t.autorretenedor),
    cliente: siNo(!!cliente),
    plazo_cliente: String(cliente?.condicion_pago_dias ?? ''),
    moneda_cliente: cliente?.moneda ?? '',
    proveedor: siNo(!!proveedor),
    plazo_proveedor: String(proveedor?.condicion_pago_dias ?? ''),
    moneda_proveedor: proveedor?.moneda ?? '',
    notas: t.notas ?? '',
    archivado: siNo(t.archivado_en !== null),
  }
  return COLUMNAS.map((c) => v[c])
}

export const exportarTerceros = (terceros: TerceroExportado[]): string[][] => [encabezados(), ...terceros.map(filaExportada)]

// Encabezados más una fila de ejemplo que el importador omite
export function plantilla(): string[][] {
  const ejemplo: Partial<Record<Columna, string>> = {
    naturaleza: 'jurídica',
    tipo_documento: 'NIT',
    numero_documento: `${PREFIJO_EJEMPLO}1`,
    razon_social: `${PREFIJO_EJEMPLO}Razón social`,
    cliente: 'sí',
    plazo_cliente: '30',
  }
  return [encabezados(), COLUMNAS.map((c) => ejemplo[c] ?? '')]
}

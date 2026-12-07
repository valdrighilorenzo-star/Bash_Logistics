import { TIPOS_DOCUMENTO } from '../../../lib/documento'
import { MONEDAS } from '../../../lib/moneda'
import { nombreNaturaleza, nombreRol, type Cambio } from './tipos'

// Textos de las pantallas de Terceros

export const plural = (n: number, uno: string, varios: string) => `${n.toLocaleString('es-CO')} ${n === 1 ? uno : varios}`
export const cuantosTerceros = (n: number) => plural(n, 'tercero', 'terceros')

export function textoPlazo(dias: number | null): string {
  if (dias === null) return 'Sin dato'
  return dias === 0 ? 'Contado' : plural(dias, 'día', 'días')
}

export const textoMoneda = (m: string | null) => m ?? 'Moneda base'
export const textoIva = (v: boolean | null) => (v === null ? 'Sin dato' : v ? 'Sí' : 'No')

// ISO 3166-1 alfa-2
const CODIGOS_PAIS =
  'AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW'

const regiones = new Intl.DisplayNames(['es'], { type: 'region' })

export const nombrePais = (codigo: string) => (/^[A-Z]{2}$/.test(codigo) ? regiones.of(codigo) ?? codigo : codigo)

export function paises(): { valor: string; label: string }[] {
  return CODIGOS_PAIS.split(' ')
    .map((valor) => ({ valor, label: nombrePais(valor) }))
    .sort((a, b) => a.label.localeCompare(b.label, 'es'))
}

/** Códigos ISO 4217 del navegador; sin esa lista, los del formato de dinero. */
export function monedas(): string[] {
  const i = Intl as unknown as { supportedValuesOf?: (clave: string) => string[] }
  return i.supportedValuesOf?.('currency') ?? Object.keys(MONEDAS).sort()
}

// ---------- Historial ----------

const CAMPOS: Record<string, string> = {
  naturaleza: 'Naturaleza',
  tipo_documento: 'Tipo de documento',
  numero_documento: 'Número',
  digito_verificacion: 'DV',
  razon_social: 'Razón social',
  nombres: 'Nombres',
  apellidos: 'Apellidos',
  nombre_comercial: 'Nombre comercial',
  responsable_iva: 'Responsable de IVA',
  regimen_simple: 'Régimen simple',
  gran_contribuyente: 'Gran contribuyente',
  autorretenedor: 'Autorretenedor',
  email: 'Correo',
  telefono: 'Teléfono',
  direccion: 'Dirección',
  municipio: 'Municipio',
  codigo_municipio: 'Código de municipio',
  pais: 'País',
  notas: 'Notas',
  nombre: 'Nombre',
  cargo: 'Cargo',
}

function valor(campo: string, v: unknown): string {
  if (campo === 'responsable_iva') return textoIva(v as boolean | null)
  if (v === null || v === undefined || v === '') return '—'
  if (typeof v === 'boolean') return v ? 'Sí' : 'No'
  if (campo === 'naturaleza') return nombreNaturaleza(String(v))
  if (campo === 'tipo_documento') return TIPOS_DOCUMENTO.find((t) => t.clave === v)?.sigla ?? String(v)
  if (campo === 'pais') return nombrePais(String(v))
  return String(v)
}

function lineas(c: Cambio): string[] {
  // Un cambio de más de 2 KB queda recortado: solo se sabe qué campos tocó
  const recortado = !!c.antes?._recortado || !!c.despues?._recortado
  return c.campos.map((k) => {
    if (k === 'archivado_en') return c.despues?.[k] ? 'Archivado' : 'Restaurado'
    const etiqueta = CAMPOS[k] ?? k
    return recortado ? `${etiqueta}: cambió` : `${etiqueta}: ${valor(k, c.antes?.[k])} → ${valor(k, c.despues?.[k])}`
  })
}

export function describirCambio(c: Cambio): string[] {
  if (c.entidad === 'vinculo') return [c.operacion === 'delete' ? 'Desvinculado de la cuenta del CRM' : 'Vinculado a una cuenta del CRM']
  if (c.entidad === 'rol') {
    const rol = `Rol ${nombreRol(c.entidad_id).toLowerCase()}`
    if (c.operacion !== 'update') return [`${rol} ${c.operacion === 'insert' ? 'añadido' : 'quitado'}`]
    return c.campos.map((k) => {
      const a = c.antes?.[k] ?? null
      const d = c.despues?.[k] ?? null
      if (k === 'condicion_pago_dias') return `${rol}: plazo ${textoPlazo(a as number | null)} → ${textoPlazo(d as number | null)}`
      return `${rol}: moneda ${textoMoneda(a as string | null)} → ${textoMoneda(d as string | null)}`
    })
  }
  if (c.entidad === 'contacto') {
    if (c.operacion === 'delete') return ['Contacto borrado']
    if (c.operacion === 'insert') return [c.despues?.nombre ? `Contacto añadido: ${String(c.despues.nombre)}` : 'Contacto añadido']
    return lineas(c).map((l) => `Contacto · ${l}`)
  }
  if (c.operacion === 'insert') return ['Tercero creado']
  if (c.operacion === 'delete') return ['Tercero borrado']
  return lineas(c)
}

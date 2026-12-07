// Documento de identificación colombiano (docs/modulos/terceros.md, 2.2):
// normalización del número, dígito de verificación del NIT, formato y la
// sugerencia del DV pegado. Las mismas reglas que terceros_normalizar_numero,
// terceros_dv y terceros_importar de supabase/esquema/25-terceros.sql; la
// prueba usa las mismas tablas de casos que la sección 23 de la simulación.
// Lo usan Terceros y el CRM; sin pantallas aquí.

export type TipoDocumento = 'cc' | 'ce' | 'ti' | 'nit' | 'pas' | 'pep' | 'ppt' | 'nit_ext' | 'doc_ext'

// El código DIAN de cada tipo no va aquí: lo fija Facturación contra el
// anexo técnico vigente (2.2)
export const TIPOS_DOCUMENTO: readonly { clave: TipoDocumento; nombre: string; sigla: string }[] = [
  { clave: 'cc', nombre: 'Cédula de ciudadanía', sigla: 'CC' },
  { clave: 'ce', nombre: 'Cédula de extranjería', sigla: 'CE' },
  { clave: 'ti', nombre: 'Tarjeta de identidad', sigla: 'TI' },
  { clave: 'nit', nombre: 'NIT', sigla: 'NIT' },
  { clave: 'pas', nombre: 'Pasaporte', sigla: 'Pasaporte' },
  { clave: 'pep', nombre: 'Permiso especial de permanencia', sigla: 'PEP' },
  { clave: 'ppt', nombre: 'Permiso por protección temporal', sigla: 'PPT' },
  { clave: 'nit_ext', nombre: 'NIT de otro país', sigla: 'NIT de otro país' },
  { clave: 'doc_ext', nombre: 'Documento de identificación extranjero', sigla: 'Documento extranjero' },
]

// Tipos de número solo con cifras y sin cero a la izquierda (check
// terceros_numero_check)
const NUMERICOS: readonly TipoDocumento[] = ['cc', 'ti', 'nit']

// Pesos de la DIAN, de la cifra de la derecha a la de la izquierda
const PESOS = [3, 7, 13, 17, 19, 23, 29, 37, 41, 43, 47, 53, 59, 67, 71]

export const esTipoDocumento = (x: string): x is TipoDocumento => TIPOS_DOCUMENTO.some((t) => t.clave === x)

export const esNumerico = (tipo: TipoDocumento) => NUMERICOS.includes(tipo)

// Número sin separadores y, en un NIT escrito con guion y una cifra al final
// («900.123.456-8», «900123456 - 8»), el DV aparte. Sin guion, todo es
// número: «9001234568» es un NIT de diez cifras (ver posibleDvPegado).
// Vacío queda en cadena vacía; la validez la decide numeroValido
export function leerDocumento(tipo: TipoDocumento, texto: string): { numero: string; dv: number | null } {
  let t = (texto ?? '').toUpperCase()
  let dv: number | null = null
  if (tipo === 'nit') {
    const m = /-\s*([0-9])\s*$/.exec(t)
    if (m) {
      dv = Number(m[1])
      t = t.slice(0, m.index)
    }
  }
  return { numero: t.replace(/[\s.,-]/g, ''), dv }
}

export const normalizarNumero = (tipo: TipoDocumento, texto: string) => leerDocumento(tipo, texto).numero

export function numeroValido(tipo: TipoDocumento, numero: string): boolean {
  return esNumerico(tipo) ? /^[1-9][0-9]{2,14}$/.test(numero) : /^[0-9A-Z]{3,20}$/.test(numero)
}

// Módulo 11 de la DIAN: solo cifras, de 1 a 15; otra entrada da null
export function calcularDv(numero: string): number | null {
  if (!/^[0-9]{1,15}$/.test(numero)) return null
  let suma = 0
  for (let i = 0; i < numero.length; i++) suma += Number(numero[numero.length - 1 - i]) * PESOS[i]
  const r = suma % 11
  return r <= 1 ? r : 11 - r
}

// Sugerencia no concluyente (2.2): un NIT escrito sin guion cuyo número
// tiene exactamente diez cifras, empieza por 8 o 9 y termina en el DV de sus
// nueve primeras. Nunca separa sola: el formulario la propone y el
// importador avisa. No detecta el NIT de una persona natural con el DV
// pegado; puede dar por pegado un número de diez cifras cuya última cifra
// coincide por azar
export function posibleDvPegado(tipo: TipoDocumento, texto: string): boolean {
  if (tipo !== 'nit') return false
  const { numero, dv } = leerDocumento(tipo, texto)
  return dv === null && /^[89][0-9]{9}$/.test(numero) && calcularDv(numero.slice(0, 9)) === Number(numero[9])
}

// Separa el DV pegado; solo se llama cuando quien guarda acepta la sugerencia
export function separarNitFusionado(texto: string): { numero: string; dv: number } | null {
  if (!posibleDvPegado('nit', texto)) return null
  const { numero } = leerDocumento('nit', texto)
  return { numero: numero.slice(0, 9), dv: Number(numero[9]) }
}

// «NIT 900.123.456-8», «CC 1.020.304», «Pasaporte AB12345». Los numéricos con
// puntos de miles; el NIT con su DV si lo hay
export function formatearDocumento(tipo: TipoDocumento, numero: string, dv?: number | null): string {
  const sigla = TIPOS_DOCUMENTO.find((t) => t.clave === tipo)?.sigla ?? tipo
  const cuerpo = esNumerico(tipo) && /^[0-9]+$/.test(numero) ? numero.replace(/\B(?=(\d{3})+(?!\d))/g, '.') : numero
  return `${sigla} ${cuerpo}${tipo === 'nit' && dv !== null && dv !== undefined ? `-${dv}` : ''}`
}

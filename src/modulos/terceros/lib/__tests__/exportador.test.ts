import { describe, expect, it } from 'vitest'
import { escribirCsv, leerCsv } from '../../../crm/lib/csv'
import { encabezados, exportarTerceros, plantilla } from '../exportador'
import { COLUMNAS, mapear } from '../importador'
import type { TerceroExportado } from '../tipos'

const tercero: TerceroExportado = {
  id: '00000000-0000-0000-0000-000000000001', naturaleza: 'juridica', tipo_documento: 'nit', numero_documento: '900123456',
  digito_verificacion: 8, razon_social: '=Empresa de prueba', nombres: null, apellidos: null, nombre_comercial: null, nombre: '=Empresa de prueba',
  responsable_iva: null, regimen_simple: false, gran_contribuyente: true, autorretenedor: false, email: null, telefono: null,
  direccion: null, municipio: null, codigo_municipio: null, pais: 'CO', notas: null, archivado_en: null, created_by: null,
  updated_by: null, created_at: '', updated_at: '', roles: [{ rol: 'proveedor', condicion_pago_dias: 0, moneda: 'USD' }],
}

describe('exportador de terceros', () => {
  it('las columnas van en el orden de la plantilla', () => {
    expect(plantilla()[0]).toEqual(encabezados())
    expect(exportarTerceros([])[0]).toHaveLength(COLUMNAS.length)
  })

  it('lo exportado se reimporta sin errores, con la fórmula neutralizada y recuperada', () => {
    const csv = escribirCsv(exportarTerceros([tercero]))
    expect(csv).toContain("'=Empresa de prueba")
    const [f] = mapear(leerCsv(csv)).filas
    expect(f.errores).toEqual([])
    expect(f.datos).toMatchObject({
      naturaleza: 'juridica', tipo_documento: 'nit', numero_documento: '900123456', digito_verificacion: '8',
      razon_social: '=Empresa de prueba', gran_contribuyente: true, archivado: false,
      roles: { proveedor: { condicion_pago_dias: 0, moneda: 'USD' } },
    })
    expect(f.datos).not.toHaveProperty('responsable_iva')
  })

  it('la fila de ejemplo de la plantilla se omite', () => {
    expect(mapear(plantilla())).toMatchObject({ error: null, omitidas: 1, filas: [] })
  })
})

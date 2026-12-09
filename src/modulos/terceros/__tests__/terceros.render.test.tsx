import { describe, expect, it, vi } from 'vitest'
import { botonesConNombre, maxUnaPrimaria, renderEstatico, sinEmojis, unH1 } from '../../../test/render'
import { FILTROS_VACIOS } from '../lib/filtros'
import type { TerceroConRoles } from '../lib/tipos'
import { ContactosVista } from '../paginas/ContactosTercero'
import { DatosTercero, FichaTerceroVista, HistorialVista } from '../paginas/FichaTercero'
import { ImportarVista } from '../paginas/Importar'
import { RolesVista } from '../paginas/RolesTercero'
import { TercerosVista } from '../paginas/Terceros'

vi.mock('react-dom', async (original) => ({ ...(await original<typeof import('react-dom')>()), createPortal: (n: unknown) => n }))
vi.stubGlobal('document', { body: {} })

const tercero: TerceroConRoles = {
  id: '00000000-0000-0000-0000-000000000001', naturaleza: 'juridica', tipo_documento: 'nit', numero_documento: '900123456',
  digito_verificacion: 8, razon_social: 'Empresa de prueba', nombres: null, apellidos: null, nombre_comercial: null,
  nombre: 'Empresa de prueba', responsable_iva: null, regimen_simple: false, gran_contribuyente: false, autorretenedor: false,
  email: null, telefono: null, direccion: null, municipio: null, codigo_municipio: null, pais: 'CO', notas: null,
  archivado_en: null, created_by: null, updated_by: null, created_at: '2026-12-07T00:00:00Z', updated_at: '2026-12-07T00:00:00Z',
  roles: ['cliente'],
}
const nada = () => {}
const reglas = (html: string, h1 = true) => {
  if (h1) unH1(html)
  maxUnaPrimaria(html)
  sinEmojis(html)
  botonesConNombre(html)
}

describe('Terceros: lista (render estático)', () => {
  const props = {
    total: 1, conteos: { total: 1, clientes: 1, proveedores: 0, sinRol: 0 }, filtros: FILTROS_VACIOS, busqueda: '',
    alBuscar: nada, alFiltrar: nada, alLimpiar: nada, alReintentar: nada, alNuevo: nada, alImportar: nada, alExportar: nada, alCargarMas: nada,
  }
  const lista = (puedeEditar: boolean, puedeExportar: boolean) =>
    renderEstatico(<TercerosVista {...props} terceros={[tercero]} puedeEditar={puedeEditar} puedeExportar={puedeExportar} />)

  it('con permisos: Nuevo tercero, Importar y Exportar; documento formateado y singular', () => {
    const html = lista(true, true)
    reglas(html)
    for (const t of ['Nuevo tercero', 'Importar', 'Exportar', 'NIT 900.123.456-8', '1 tercero', 'ter-tabla', 'ter-tarjetas']) expect(html).toContain(t)
    // Un contador en cero no se pinta
    expect(html).not.toContain('Proveedores')
  })

  it('sin edit_terceros ni exportar_terceros no hay alta, importación ni exportación', () => {
    const html = lista(false, false)
    reglas(html)
    for (const t of ['Nuevo tercero', 'Importar', 'Exportar']) expect(html).not.toContain(t)
  })

  it('cargando, vacío, vacío con filtros y error', () => {
    const vista = (p: object) => renderEstatico(<TercerosVista {...props} total={0} conteos={null} terceros={[]} puedeEditar puedeExportar={false} {...p} />)
    expect(vista({ terceros: null })).toContain('skel')
    expect(vista({})).toContain('Todavía no hay terceros.')
    expect(vista({ filtros: { ...FILTROS_VACIOS, rol: 'cliente' } })).toContain('Quitar filtros')
    expect(vista({ error: 'No se pudo completar la operación.' })).toContain('Reintentar')
  })
})

describe('Terceros: ficha (render estático)', () => {
  const props = { tercero, activa: 'datos' as const, alCambiar: nada, alEditar: nada, alArchivar: nada, alBorrar: nada }

  it('Borrar solo administrador; Editar y Archivar con edit_terceros; sin pestaña CRM', () => {
    const editor = renderEstatico(<FichaTerceroVista {...props} puedeEditar esAdmin={false} verHistorial />)
    reglas(editor)
    expect(editor).toContain('Archivar')
    expect(editor).not.toContain('Borrar')
    expect(editor).toContain('Historial')
    expect(editor).not.toContain('CRM')
    const lector = renderEstatico(<FichaTerceroVista {...props} puedeEditar={false} esAdmin verHistorial={false} />)
    expect(lector).toContain('Borrar')
    expect(lector).not.toContain('Editar')
    expect(lector).not.toContain('Historial')
  })

  it('la sección Compras solo la ve quien ve Compras', () => {
    expect(renderEstatico(<FichaTerceroVista {...props} puedeEditar={false} esAdmin={false} verHistorial={false} />)).not.toContain('Compras')
    expect(renderEstatico(<FichaTerceroVista {...props} puedeEditar={false} esAdmin={false} verHistorial={false} verCompras />)).toContain('Compras')
  })

  it('datos: IVA sin dato y país con nombre', () => {
    const html = renderEstatico(<DatosTercero tercero={tercero} />)
    expect(html).toContain('Sin dato')
    expect(html).toContain('Colombia')
  })

  it('roles y contactos sin edit_terceros no tienen acciones', () => {
    const roles = [{ tercero_id: tercero.id, rol: 'proveedor' as const, condicion_pago_dias: 0, moneda: null, updated_at: '' }]
    const r = renderEstatico(<RolesVista roles={roles} puedeEditar={false} alAnadir={nada} alEditar={nada} alQuitar={nada} />)
    expect(r).toContain('Contado')
    expect(r).toContain('Moneda base')
    expect(r).not.toContain('<button')
    const contactos = [{ id: 'c1', tercero_id: tercero.id, nombre: 'Contacto de prueba', cargo: null, email: null, telefono: null, notas: null, updated_at: '' }]
    const c = renderEstatico(<ContactosVista contactos={contactos} puedeEditar={false} alNuevo={nada} alEditar={nada} alBorrar={nada} />)
    expect(c).not.toContain('<button')
  })

  it('historial: cargando, vacío y error', () => {
    expect(renderEstatico(<HistorialVista lista={null} personas={[]} />)).toContain('skel')
    expect(renderEstatico(<HistorialVista lista={[]} personas={[]} />)).toContain('Sin cambios registrados.')
    expect(renderEstatico(<HistorialVista lista={null} personas={[]} error="Falló." alReintentar={nada} />)).toContain('Reintentar')
  })
})

describe('Terceros: importar (render estático)', () => {
  it('el botón de escribir dice el número en singular', () => {
    const html = renderEstatico(
      <ImportarVista
        estado={{ fase: 'vista', mapeo: { error: null, filas: [], omitidas: 0 }, previa: [{ fila: 2, accion: 'crear', errores: [], avisos: [] }] }}
        alArchivo={nada} alPlantilla={nada} alEscribir={nada} alCancelar={nada} alReporte={nada} alCerrar={nada}
      />,
    )
    reglas(html, false)
    expect(html).toContain('Importar 1 tercero<')
  })
})

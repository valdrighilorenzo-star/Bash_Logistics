import { lazy } from 'react'
import type { ModuloShell } from '..'
import { formatearDocumento } from '../../lib/documento'
import { buscarTerceros } from './lib/datos'
import { FILTROS_VACIOS } from './lib/filtros'

// Lo que Terceros aporta al shell: rutas bajo /terceros y búsqueda en Ctrl+K

const Rutas = lazy(() => import('./RutasTerceros'))

const shell: ModuloShell = {
  Rutas,
  busquedas: [
    {
      grupo: 'Terceros',
      buscar: async (termino) => {
        const { filas } = await buscarTerceros({ ...FILTROS_VACIOS, q: termino }, 0, 5)
        return filas.map((t) => ({
          key: t.id,
          title: t.nombre,
          meta: formatearDocumento(t.tipo_documento, t.numero_documento, t.digito_verificacion),
          to: `/terceros/${t.id}`,
        }))
      },
    },
  ],
}

export default shell

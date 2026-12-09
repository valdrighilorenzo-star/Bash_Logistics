import { lazy } from 'react'
import type { ModuloShell } from '..'

// Lo que Compras aporta al shell: rutas bajo /compras y la pestaña de
// Administración (umbral de aprobación, solo administrador). Sin Ctrl+K en
// esta fase.

const Rutas = lazy(() => import('./RutasCompras'))
const AjustesCompras = lazy(() => import('./admin/AjustesCompras'))

const shell: ModuloShell = {
  Rutas,
  pestanasAdmin: [{ id: 'compras', label: 'Compras', grupo: 'Módulos', acceso: 'admin', Componente: AjustesCompras }],
}

export default shell

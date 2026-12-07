import { lazy } from 'react'
import type { ModuloShell } from '..'

// Lo que Existencias aporta al shell: rutas bajo /inventario y la pestaña de
// Administración (existencias negativas, solo administrador). Sin Ctrl+K en
// esta fase.

const Rutas = lazy(() => import('./RutasInventario'))
const AjustesExistencias = lazy(() => import('./admin/AjustesExistencias'))

const shell: ModuloShell = {
  Rutas,
  pestanasAdmin: [{ id: 'inventario', label: 'Existencias', grupo: 'Módulos', acceso: 'admin', Componente: AjustesExistencias }],
}

export default shell

import { lazy } from 'react'
import type { ModuloShell } from '..'

// Lo que Compras aporta al shell: rutas bajo /compras. La pestaña de
// Administración (umbral de aprobación) llega en su paso. Sin Ctrl+K en esta
// fase.

const Rutas = lazy(() => import('./RutasCompras'))

const shell: ModuloShell = { Rutas }

export default shell

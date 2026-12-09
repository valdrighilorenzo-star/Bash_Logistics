import { useCallback, useEffect, useState } from 'react'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAvisos } from '../../../context/AvisosContext'
import { useConfirmar } from '../../../lib/confirmar'
import { leerRoles, quitarRol, traducirError } from '../lib/datos'
import { nombreRol, ROLES, type Rol } from '../lib/tipos'
import { textoMoneda, textoPlazo } from '../lib/vistas'
import FormRol from './FormRol'

type VistaProps = {
  roles: Rol[] | null
  puedeEditar: boolean
  error?: string | null
  alReintentar?: () => void
  alAnadir: () => void
  alEditar: (r: Rol) => void
  alQuitar: (r: Rol) => void
}

export function RolesVista(p: VistaProps) {
  if (p.error) return <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
  if (p.roles === null) return <SkeletonLineas n={3} />
  return (
    <>
      {p.puedeEditar && p.roles.length < ROLES.length && (
        <div className="ter-acciones">
          <button type="button" className="btn-ghost" onClick={p.alAnadir}>
            Añadir rol
          </button>
        </div>
      )}
      {p.roles.length === 0 ? (
        <EstadoVacio causa="Sin rol de cliente ni de proveedor." />
      ) : (
        <ul className="ter-lista">
          {p.roles.map((r) => (
            <li key={r.rol} className="ter-linea">
              <div>
                <strong>{nombreRol(r.rol)}</strong>
                <div className="small muted">
                  Condición de pago: {textoPlazo(r.condicion_pago_dias)} · {textoMoneda(r.moneda)}
                </div>
              </div>
              {p.puedeEditar && (
                <div className="ter-botones">
                  <button type="button" className="btn-ghost" onClick={() => p.alEditar(r)}>
                    Editar
                  </button>
                  <button type="button" className="btn-ghost btn-danger" onClick={() => p.alQuitar(r)}>
                    Quitar
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
    </>
  )
}

export default function RolesTercero({ terceroId, puedeEditar }: { terceroId: string; puedeEditar: boolean }) {
  const avisar = useAvisos()
  const confirmar = useConfirmar()
  const [roles, setRoles] = useState<Rol[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  // undefined: cerrado; null: alta
  const [editando, setEditando] = useState<Rol | null | undefined>(undefined)

  const recargar = useCallback(
    () =>
      leerRoles(terceroId).then(
        (r) => {
          setRoles(r)
          setError(null)
        },
        (e) => setError(traducirError(e)),
      ),
    [terceroId],
  )
  useEffect(() => {
    void recargar()
  }, [recargar])

  function cerrar(mensaje: string, tono?: 'error') {
    setEditando(undefined)
    avisar(mensaje, tono)
    void recargar()
  }

  async function quitar(r: Rol) {
    if (!(await confirmar({ titulo: `¿Quitar el rol ${nombreRol(r.rol).toLowerCase()}?`, accion: 'Quitar', peligro: true }))) return
    quitarRol(terceroId, r.rol).then(
      () => cerrar('Rol quitado'),
      (e) => avisar(traducirError(e), 'error'),
    )
  }

  return (
    <>
      <RolesVista
        roles={roles}
        puedeEditar={puedeEditar}
        error={error}
        alReintentar={() => {
          setError(null)
          setRoles(null)
          void recargar()
        }}
        alAnadir={() => setEditando(null)}
        alEditar={setEditando}
        alQuitar={quitar}
      />
      {editando !== undefined && roles && (
        <FormRol
          terceroId={terceroId}
          rol={editando}
          libres={ROLES.map((r) => r.valor).filter((v) => !roles.some((x) => x.rol === v))}
          onClose={() => setEditando(undefined)}
          onGuardado={() => cerrar('Rol guardado')}
          onRepetido={() => cerrar('Ya tiene ese rol', 'error')}
        />
      )}
    </>
  )
}

import { useCallback, useEffect, useState } from 'react'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAvisos } from '../../../context/AvisosContext'
import { useConfirmar } from '../../../lib/confirmar'
import { borrarContacto, leerContactos, traducirError } from '../lib/datos'
import type { Contacto } from '../lib/tipos'
import FormContacto from './FormContacto'

type VistaProps = {
  contactos: Contacto[] | null
  puedeEditar: boolean
  error?: string | null
  alReintentar?: () => void
  alNuevo: () => void
  alEditar: (c: Contacto) => void
  alBorrar: (c: Contacto) => void
}

export function ContactosVista(p: VistaProps) {
  if (p.error) return <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
  if (p.contactos === null) return <SkeletonLineas n={3} />
  const acciones = (c: Contacto) => (
    <div className="ter-botones">
      <button type="button" className="btn-ghost" onClick={() => p.alEditar(c)}>
        Editar
      </button>
      <button type="button" className="btn-ghost btn-danger" onClick={() => p.alBorrar(c)}>
        Borrar
      </button>
    </div>
  )
  return (
    <>
      {p.puedeEditar && (
        <div className="ter-acciones">
          <button type="button" className="btn-ghost" onClick={p.alNuevo}>
            Nuevo contacto
          </button>
        </div>
      )}
      {p.contactos.length === 0 ? (
        <EstadoVacio causa="Sin contactos." />
      ) : (
        <>
          <div className="table-scroll ter-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Nombre</th>
                  <th scope="col">Cargo</th>
                  <th scope="col">Correo</th>
                  <th scope="col">Teléfono</th>
                  {p.puedeEditar && <th scope="col">Acciones</th>}
                </tr>
              </thead>
              <tbody>
                {p.contactos.map((c) => (
                  <tr key={c.id}>
                    <td>
                      {c.nombre}
                      {c.notas && <div className="small muted ter-notas">{c.notas}</div>}
                    </td>
                    <td>{c.cargo ?? '—'}</td>
                    <td>{c.email ?? '—'}</td>
                    <td>{c.telefono ?? '—'}</td>
                    {p.puedeEditar && <td>{acciones(c)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="ter-tarjetas">
            {p.contactos.map((c) => (
              <li key={c.id} className="ter-tarjeta">
                <strong>{c.nombre}</strong>
                <div className="small muted">{[c.cargo, c.email, c.telefono].filter(Boolean).join(' · ')}</div>
                {c.notas && <div className="small muted ter-notas">{c.notas}</div>}
                {p.puedeEditar && acciones(c)}
              </li>
            ))}
          </ul>
        </>
      )}
    </>
  )
}

export default function ContactosTercero({ terceroId, puedeEditar }: { terceroId: string; puedeEditar: boolean }) {
  const avisar = useAvisos()
  const confirmar = useConfirmar()
  const [contactos, setContactos] = useState<Contacto[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  // undefined: cerrado; null: alta
  const [editando, setEditando] = useState<Contacto | null | undefined>(undefined)

  const recargar = useCallback(
    () =>
      leerContactos(terceroId).then(
        (c) => {
          setContactos(c)
          setError(null)
        },
        (e) => setError(traducirError(e)),
      ),
    [terceroId],
  )
  useEffect(() => {
    void recargar()
  }, [recargar])

  async function borrar(c: Contacto) {
    const si = await confirmar({ titulo: `¿Borrar el contacto «${c.nombre}»?`, texto: 'No se puede deshacer.', accion: 'Borrar', peligro: true })
    if (!si) return
    borrarContacto(c.id).then(
      () => {
        avisar('Contacto borrado')
        void recargar()
      },
      (e) => avisar(traducirError(e), 'error'),
    )
  }

  return (
    <>
      <ContactosVista
        contactos={contactos}
        puedeEditar={puedeEditar}
        error={error}
        alReintentar={() => {
          setError(null)
          setContactos(null)
          void recargar()
        }}
        alNuevo={() => setEditando(null)}
        alEditar={setEditando}
        alBorrar={borrar}
      />
      {editando !== undefined && (
        <FormContacto
          terceroId={terceroId}
          contacto={editando}
          onClose={() => {
            setEditando(undefined)
            // Un alta que falló a medias puede haber quedado guardada
            void recargar()
          }}
          onGuardado={() => {
            setEditando(undefined)
            avisar('Contacto guardado')
            void recargar()
          }}
        />
      )}
    </>
  )
}

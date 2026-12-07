import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLista } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { useIdAlta } from '../../../lib/idAlta'
import { normalizarCodigo } from '../../productos/lib/codigo'
import { archivarBodega, crearBodega, productosPorBodega, renombrarBodega, traducirError } from '../lib/datos'
import type { Bodega } from '../lib/tipos'
import { Secciones, useBodegas } from './comun'

const RE_CODIGO_BODEGA = /^[A-Z0-9][A-Z0-9_-]{0,19}$/

function DialogoBodega({ bodega, onClose, onGuardado }: { bodega: Bodega | null; onClose: () => void; onGuardado: () => void }) {
  const [codigo, setCodigo] = useState(bodega?.codigo ?? '')
  const [nombre, setNombre] = useState(bodega?.nombre ?? '')
  const original = useRef(`${codigo}|${nombre}`)
  const [errores, setErrores] = useState<{ codigo?: string; nombre?: string }>({})
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const alta = useIdAlta()

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const c = normalizarCodigo(codigo)
    const n = nombre.trim()
    const malos: typeof errores = {}
    if (!bodega && !RE_CODIGO_BODEGA.test(c)) malos.codigo = 'Hasta 20 letras sin tilde, cifras, guion o guion bajo.'
    if (!n) malos.nombre = 'Falta el nombre.'
    setErrores(malos)
    if (Object.keys(malos).length) return
    setError(null)
    setGuardando(true)
    try {
      if (bodega) await renombrarBodega(bodega.id, n)
      else await crearBodega(alta.id(), { codigo: c, nombre: n })
      alta.renovar()
      onGuardado()
    } catch (err) {
      setError(traducirError(err, { entidad: 'bodega' }))
    } finally {
      setGuardando(false)
    }
  }

  const aviso = (m?: string) =>
    m && (
      <span className="error small" role="alert">
        {m}
      </span>
    )

  return (
    <Dialogo
      titulo={bodega ? 'Renombrar bodega' : 'Nueva bodega'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => `${codigo}|${nombre}` !== original.current}
      guardando={guardando}
    >
      <div className="inv-form">
        {!bodega && (
          <label>
            <span>Código *</span>
            <input autoComplete="off" required maxLength={20} placeholder="B2" value={codigo} onChange={(e) => setCodigo(e.target.value)} />
            {aviso(errores.codigo)}
          </label>
        )}
        <label>
          <span>Nombre *</span>
          <input autoComplete="off" required maxLength={80} placeholder="Bodega secundaria" value={nombre} onChange={(e) => setNombre(e.target.value)} />
          {aviso(errores.nombre)}
        </label>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando}>
          {guardando ? 'Guardando…' : 'Guardar'}
        </button>
      </div>
    </Dialogo>
  )
}

type VistaProps = {
  bodegas: Bodega[] | null
  // null: sin dato (cargando o no se pudo leer)
  conteo: Map<string, number> | null
  archivadas: boolean
  puedeEditar: boolean
  error?: string | null
  alFiltrar: (archivadas: boolean) => void
  alReintentar: () => void
  alNueva: () => void
  alRenombrar: (b: Bodega) => void
  alArchivar: (b: Bodega) => void
}

export function BodegasVista(p: VistaProps) {
  const lista = p.bodegas?.filter((b) => p.archivadas || !b.archivado_en) ?? null
  return (
    <div className="page page-inventario">
      <CabeceraPagina titulo="Bodegas" pestanas={<Secciones />}>
        {p.puedeEditar && (
          <button type="button" className="btn-primary" onClick={p.alNueva}>
            Nueva bodega
          </button>
        )}
      </CabeceraPagina>
      <BarraFiltros
        filtros={[
          { id: 'archivadas', etiqueta: 'Archivadas', valor: p.archivadas ? '1' : '', opciones: [{ valor: '', label: 'Sin archivadas' }, { valor: '1', label: 'Con archivadas' }] },
        ]}
        alCambiar={(_, v) => p.alFiltrar(v === '1')}
        alLimpiar={() => p.alFiltrar(false)}
      />
      {p.error ? (
        <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
      ) : lista === null ? (
        <SkeletonLista n={3} avatar={false} lineas={1} />
      ) : lista.length === 0 ? (
        <EstadoVacio
          causa="No hay bodegas."
          accion={
            p.puedeEditar ? (
              <button type="button" className="btn-ghost" onClick={p.alNueva}>
                Nueva bodega
              </button>
            ) : undefined
          }
        />
      ) : (
        <div className="table-scroll">
          <table className="table">
            <thead>
              <tr>
                <th scope="col">Código</th>
                <th scope="col">Nombre</th>
                <th scope="col" className="inv-num">Productos con saldo</th>
                {p.puedeEditar && <th scope="col">Acciones</th>}
              </tr>
            </thead>
            <tbody>
              {lista.map((b) => (
                <tr key={b.id} className={b.archivado_en ? 'row-inactive' : undefined}>
                  <td className="inv-codigo">{b.codigo}</td>
                  <td>
                    {b.nombre}
                    {b.archivado_en && <span className="muted"> · archivada</span>}
                  </td>
                  <td className="inv-num">{p.conteo ? p.conteo.get(b.id) ?? 0 : '—'}</td>
                  {p.puedeEditar && (
                    <td className="actions">
                      <button type="button" className="btn-ghost btn-small" onClick={() => p.alRenombrar(b)}>
                        Renombrar
                      </button>
                      <button type="button" className="btn-ghost btn-small" onClick={() => p.alArchivar(b)}>
                        {b.archivado_en ? 'Restaurar' : 'Archivar'}
                      </button>
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  )
}

export default function Bodegas() {
  const { hasPerm } = useAuth()
  const avisar = useAvisos()
  const [params, setParams] = useSearchParams()
  const { bodegas, cargadas, error, recargar } = useBodegas()
  const [conteo, setConteo] = useState<Map<string, number> | null>(null)
  const [abierta, setAbierta] = useState<{ bodega: Bodega | null } | null>(null)
  const puedeEditar = hasPerm('edit_inventario')

  const contar = useCallback(() => {
    productosPorBodega().then(setConteo, () => setConteo(null))
  }, [])
  useEffect(contar, [contar])

  return (
    <>
      <BodegasVista
        bodegas={cargadas ? bodegas : null}
        conteo={conteo}
        archivadas={params.get('archivadas') === '1'}
        puedeEditar={puedeEditar}
        error={error}
        alFiltrar={(v) => setParams(v ? { archivadas: '1' } : {}, { replace: true })}
        alReintentar={() => {
          void recargar()
          contar()
        }}
        alNueva={() => setAbierta({ bodega: null })}
        alRenombrar={(b) => setAbierta({ bodega: b })}
        alArchivar={(b) =>
          void archivarBodega(b.id, !b.archivado_en).then(
            () => {
              avisar(b.archivado_en ? 'Bodega restaurada' : 'Bodega archivada')
              void recargar()
            },
            (e) => avisar(traducirError(e, { entidad: 'bodega' }), 'error'),
          )
        }
      />
      {abierta && puedeEditar && (
        <DialogoBodega
          bodega={abierta.bodega}
          onClose={() => setAbierta(null)}
          onGuardado={() => {
            setAbierta(null)
            avisar('Bodega guardada')
            void recargar()
          }}
        />
      )}
    </>
  )
}

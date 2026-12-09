import { lazy, Suspense, useCallback, useEffect, useRef, useState, type ReactNode } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import CabeceraPagina from '../../../components/CabeceraPagina'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import Pestanas, { PanelPestana, type Pestana } from '../../../components/Pestanas'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { useInstalacion } from '../../../context/InstalacionContext'
import { useConfirmar } from '../../../lib/confirmar'
import { formatearDocumento, TIPOS_DOCUMENTO } from '../../../lib/documento'
import { puedeVerModulo } from '../../../lib/modulos'
import { leerPersonas, type Persona } from '../../productos/lib/datos'
import { esUuid } from '../../productos/lib/filtros'
import { fmtFechaHora } from '../../productos/lib/vistas'
import { archivarTercero, borrarTercero, leerHistorial, leerTercero, traducirError } from '../lib/datos'
import { nombreNaturaleza, type Cambio, type Tercero } from '../lib/tipos'
import { describirCambio, nombrePais, textoIva } from '../lib/vistas'
import ContactosTercero from './ContactosTercero'
import FormTercero from './FormTercero'
import RolesTercero from './RolesTercero'

const ID_BASE = 'ter-ficha'
const NO_EXISTE = 'El tercero no existe o no tienes acceso.'

// La trae Compras: solo se descarga al abrir su pestaña
const OrdenesProveedor = lazy(() => import('../../compras/paginas/OrdenesProveedor'))

export type PestanaFicha = 'datos' | 'roles' | 'contactos' | 'compras' | 'historial'

// El historial solo lo lee quien ve Terceros (3.2); las órdenes, quien ve Compras
export const pestanasFicha = (verHistorial: boolean, verCompras = false): Pestana<PestanaFicha>[] => [
  { id: 'datos', label: 'Datos' },
  { id: 'roles', label: 'Roles' },
  { id: 'contactos', label: 'Contactos' },
  ...(verCompras ? [{ id: 'compras' as const, label: 'Compras' }] : []),
  ...(verHistorial ? [{ id: 'historial' as const, label: 'Historial' }] : []),
]

export function DatosTercero({ tercero: t }: { tercero: Tercero }) {
  const siNo = (b: boolean) => (b ? 'Sí' : 'No')
  const filas: [string, ReactNode][] = [
    ['Naturaleza', nombreNaturaleza(t.naturaleza)],
    ['Tipo de documento', TIPOS_DOCUMENTO.find((x) => x.clave === t.tipo_documento)?.nombre],
    ['Documento', formatearDocumento(t.tipo_documento, t.numero_documento, t.digito_verificacion)],
    ...(t.naturaleza === 'juridica'
      ? ([['Razón social', t.razon_social]] as [string, ReactNode][])
      : ([['Nombres', t.nombres], ['Apellidos', t.apellidos]] as [string, ReactNode][])),
    ['Nombre comercial', t.nombre_comercial],
    ['Responsable de IVA', textoIva(t.responsable_iva)],
    ['Régimen simple', siNo(t.regimen_simple)],
    ['Gran contribuyente', siNo(t.gran_contribuyente)],
    ['Autorretenedor', siNo(t.autorretenedor)],
    ['Correo', t.email],
    ['Teléfono', t.telefono],
    ['Dirección', t.direccion],
    ['Municipio', t.municipio],
    ['Código de municipio', t.codigo_municipio],
    ['País', nombrePais(t.pais)],
    ['Notas', t.notas && <span className="ter-notas">{t.notas}</span>],
    ['Creado', fmtFechaHora(t.created_at)],
    ['Actualizado', fmtFechaHora(t.updated_at)],
  ]
  return (
    <dl className="ter-datos">
      {filas.map(([k, v]) => (
        <div key={k} style={{ display: 'contents' }}>
          <dt>{k}</dt>
          <dd>{v || '—'}</dd>
        </div>
      ))}
    </dl>
  )
}

export function HistorialVista(p: {
  lista: Cambio[] | null
  personas: Persona[]
  error?: string | null
  hayMas?: boolean
  alCargarMas?: () => void
  alReintentar?: () => void
}) {
  if (p.error && !p.lista?.length) return <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
  if (p.lista === null) return <SkeletonLineas n={4} />
  if (p.lista.length === 0) return <EstadoVacio causa="Sin cambios registrados." />
  return (
    <>
      {p.error && (
        <p className="error" role="alert">
          {p.error}
        </p>
      )}
      <ul className="ter-lista">
        {p.lista.map((c) => (
          <li key={c.id}>
            {describirCambio(c).map((l, i) => (
              <div key={i}>{l}</div>
            ))}
            <div className="small muted">
              {fmtFechaHora(c.created_at)} · {p.personas.find((x) => x.id === c.autor_id)?.nombre ?? '—'}
            </div>
          </li>
        ))}
      </ul>
      {p.hayMas && p.alCargarMas && (
        <div className="ter-mas">
          <button type="button" className="btn-ghost" onClick={p.alCargarMas}>
            Cargar más
          </button>
        </div>
      )}
    </>
  )
}

const PAGINA_HISTORIAL = 200

function Historial({ tercero }: { tercero: Tercero }) {
  const [lista, setLista] = useState<Cambio[] | null>(null)
  const [hayMas, setHayMas] = useState(false)
  const [personas, setPersonas] = useState<Persona[]>([])
  const [error, setError] = useState<string | null>(null)
  const seq = useRef(0)
  const cargar = useCallback(
    (limite: number) => {
      const n = ++seq.current
      setError(null)
      leerHistorial(tercero.id, limite).then(
        (r) => {
          if (n !== seq.current) return
          setLista(r.lista)
          setHayMas(r.hayMas)
        },
        (e) => {
          if (n === seq.current) setError(traducirError(e))
        },
      )
    },
    [tercero.id],
  )
  useEffect(() => {
    cargar(PAGINA_HISTORIAL)
    // Sin los nombres, el historial se lee igual con «—»
    leerPersonas().then(setPersonas, () => {})
  }, [cargar, tercero.updated_at])
  return (
    <HistorialVista
      lista={lista}
      personas={personas}
      error={error}
      hayMas={hayMas}
      alReintentar={() => cargar(PAGINA_HISTORIAL)}
      alCargarMas={() => cargar((lista?.length ?? 0) + PAGINA_HISTORIAL)}
    />
  )
}

type VistaProps = {
  tercero: Tercero | null
  error?: string | null
  activa: PestanaFicha
  puedeEditar: boolean
  esAdmin: boolean
  verHistorial: boolean
  verCompras?: boolean
  alCambiar: (p: PestanaFicha) => void
  alEditar: () => void
  alArchivar: () => void
  alBorrar: () => void
  alReintentar?: () => void
  children?: ReactNode
}

export function FichaTerceroVista(p: VistaProps) {
  const t = p.tercero
  if (!t) {
    return (
      <div className="page page-terceros">
        <CabeceraPagina titulo="Tercero" />
        {p.error && p.error !== NO_EXISTE ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : p.error ? (
          <EstadoVacio
            causa={p.error}
            accion={
              <Link to="/terceros" className="btn-ghost">
                Volver a terceros
              </Link>
            }
          />
        ) : (
          <SkeletonLineas n={6} />
        )}
      </div>
    )
  }
  return (
    <div className="page page-terceros">
      <CabeceraPagina
        titulo={t.nombre}
        sufijo={`${formatearDocumento(t.tipo_documento, t.numero_documento, t.digito_verificacion)}${t.archivado_en ? ' · archivado' : ''}`}
        pestanas={<Pestanas pestanas={pestanasFicha(p.verHistorial, p.verCompras)} activa={p.activa} onCambiar={p.alCambiar} etiqueta="Secciones del tercero" idBase={ID_BASE} />}
      >
        <Link to="/terceros" className="btn-ghost">
          Terceros
        </Link>
        {p.puedeEditar && (
          <>
            <button type="button" className="btn-ghost" onClick={p.alEditar}>
              Editar
            </button>
            <button type="button" className="btn-ghost" onClick={p.alArchivar}>
              {t.archivado_en ? 'Restaurar' : 'Archivar'}
            </button>
          </>
        )}
        {p.esAdmin && (
          <button type="button" className="btn-ghost btn-danger" onClick={p.alBorrar}>
            Borrar
          </button>
        )}
      </CabeceraPagina>
      <PanelPestana idBase={ID_BASE} id={p.activa}>
        {p.children}
      </PanelPestana>
    </div>
  )
}

function Ficha({ id }: { id: string }) {
  const { hasPerm, profile } = useAuth()
  const avisar = useAvisos()
  const confirmar = useConfirmar()
  const navigate = useNavigate()
  // Sin forma de uuid no existe: no se pregunta a la base
  const idValido = esUuid(id)
  const [tercero, setTercero] = useState<Tercero | null>(null)
  const [error, setError] = useState<string | null>(idValido ? null : NO_EXISTE)
  const [activa, setActiva] = useState<PestanaFicha>('datos')
  const [editando, setEditando] = useState(false)
  const puedeEditar = hasPerm('edit_terceros')
  const { activos } = useInstalacion()
  // Módulo activo y con su permiso app_, la misma regla del menú
  const verHistorial = puedeVerModulo('terceros', profile?.roles ?? null, profile?.permissions ?? null, activos)
  const verCompras = puedeVerModulo('compras', profile?.roles ?? null, profile?.permissions ?? null, activos)

  const recargar = useCallback(
    () =>
      leerTercero(id).then(
        (t) => {
          setTercero(t)
          setError(null)
        },
        (e) => setError((e as { code?: string }).code === 'PGRST116' ? NO_EXISTE : traducirError(e)),
      ),
    [id],
  )
  useEffect(() => {
    if (idValido) void recargar()
  }, [idValido, recargar])

  function archivar() {
    if (!tercero) return
    const archivando = !tercero.archivado_en
    archivarTercero(tercero.id, archivando).then(
      () => {
        avisar(archivando ? 'Tercero archivado' : 'Tercero restaurado')
        void recargar()
      },
      (e) => avisar(traducirError(e), 'error'),
    )
  }

  async function borrar() {
    if (!tercero) return
    const si = await confirmar({ titulo: `¿Borrar «${tercero.nombre}» con sus roles y contactos?`, texto: 'No se puede deshacer.', accion: 'Borrar', peligro: true })
    if (!si) return
    borrarTercero(tercero.id).then(
      () => {
        avisar('Tercero borrado')
        navigate('/terceros')
      },
      (e) => avisar(traducirError(e, { borrando: true }), 'error'),
    )
  }

  let panel: ReactNode = null
  if (tercero) {
    if (activa === 'datos') panel = <DatosTercero tercero={tercero} />
    else if (activa === 'roles') panel = <RolesTercero terceroId={tercero.id} puedeEditar={puedeEditar} />
    else if (activa === 'contactos') panel = <ContactosTercero terceroId={tercero.id} puedeEditar={puedeEditar} />
    else if (activa === 'compras') {
      panel = verCompras && (
        <Suspense fallback={<SkeletonLineas n={3} />}>
          <OrdenesProveedor terceroId={tercero.id} />
        </Suspense>
      )
    } else panel = <Historial tercero={tercero} />
  }

  return (
    <>
      <FichaTerceroVista
        tercero={tercero}
        error={error}
        activa={activa}
        puedeEditar={puedeEditar}
        esAdmin={!!profile?.roles.includes('admin')}
        verHistorial={verHistorial}
        verCompras={verCompras}
        alCambiar={setActiva}
        alEditar={() => setEditando(true)}
        alArchivar={archivar}
        alBorrar={borrar}
        alReintentar={() => {
          setError(null)
          void recargar()
        }}
      >
        {panel}
      </FichaTerceroVista>
      {editando && tercero && (
        <FormTercero
          tercero={tercero}
          onClose={() => {
            setEditando(false)
            // Tras un conflicto, la ficha muestra lo que guardó la otra persona
            void recargar()
          }}
          onGuardado={(t) => {
            setTercero(t)
            setEditando(false)
            avisar('Tercero guardado')
          }}
        />
      )}
    </>
  )
}

export default function FichaTercero() {
  const { id = '' } = useParams<{ id: string }>()
  // Con otro id se monta de nuevo: las respuestas del anterior no se aplican
  return <Ficha key={id} id={id} />
}

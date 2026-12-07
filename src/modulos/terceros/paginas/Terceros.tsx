import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import Resumen from '../../../components/Resumen'
import { SkeletonFilas, SkeletonLista } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { formatearDocumento } from '../../../lib/documento'
import { alternarFiltro, partirFiltro } from '../../../lib/resumen'
import { buscarTerceros, contarTerceros, traducirError, type Conteos } from '../lib/datos'
import { aParametros, desdeParametros, FILTROS_VACIOS, filtrosActivos, type FiltrosTerceros } from '../lib/filtros'
import { NATURALEZAS, nombreRol, ROLES, type TerceroConRoles } from '../lib/tipos'
import { cuantosTerceros } from '../lib/vistas'
import Exportar from './Exportar'
import FormTercero from './FormTercero'
import Importar from './Importar'

const PAGINA = 50

type VistaProps = {
  terceros: TerceroConRoles[] | null
  total: number
  conteos: Conteos | null
  errorConteos?: string | null
  filtros: FiltrosTerceros
  busqueda: string
  puedeEditar: boolean
  puedeExportar: boolean
  error?: string | null
  alBuscar: (q: string) => void
  alFiltrar: (id: keyof FiltrosTerceros, valor: string) => void
  alLimpiar: () => void
  alReintentar: () => void
  alNuevo: () => void
  alImportar: () => void
  alExportar: () => void
  alCargarMas: () => void
}

const documento = (t: TerceroConRoles) => formatearDocumento(t.tipo_documento, t.numero_documento, t.digito_verificacion)
const marcas = (t: TerceroConRoles) => t.roles.map(nombreRol).join(' · ')

export function TercerosVista(p: VistaProps) {
  const navigate = useNavigate()
  const archivado = (t: TerceroConRoles) => t.archivado_en && <span className="muted"> · Archivado</span>
  const cabecera = (
    <thead>
      <tr>
        <th scope="col">Nombre</th>
        <th scope="col">Documento</th>
        <th scope="col">Roles</th>
        <th scope="col">Municipio</th>
        <th scope="col">Teléfono</th>
        <th scope="col">Correo</th>
      </tr>
    </thead>
  )
  const cuenta = (label: string, n: number, rol: string) => ({ label, n, filtro: `rol|${rol}`, activa: p.filtros.rol === rol })
  return (
    <div className="page page-terceros">
      <CabeceraPagina titulo="Terceros">
        {p.puedeEditar && (
          <button type="button" className="btn-ghost" onClick={p.alImportar}>
            Importar
          </button>
        )}
        {p.puedeExportar && (
          <button type="button" className="btn-ghost" onClick={p.alExportar}>
            Exportar
          </button>
        )}
        {p.puedeEditar && (
          <button type="button" className="btn-primary" onClick={p.alNuevo}>
            Nuevo tercero
          </button>
        )}
      </CabeceraPagina>

      {p.conteos ? (
        <Resumen
          destacado={{ label: 'Terceros', valor: p.conteos.total.toLocaleString('es-CO') }}
          cuentas={[
            cuenta('Clientes', p.conteos.clientes, 'cliente'),
            cuenta('Proveedores', p.conteos.proveedores, 'proveedor'),
            { label: 'Sin rol', n: p.conteos.sinRol },
          ]}
          alFiltrar={(par) => {
            const f = partirFiltro(par)
            if (f) p.alFiltrar('rol', alternarFiltro(p.filtros.rol, f.valor))
          }}
        />
      ) : (
        // Si la lista también falló, basta con su Reintentar
        p.errorConteos && !p.error && <ErrorCarga causa={p.errorConteos} alReintentar={p.alReintentar} />
      )}

      <BarraFiltros
        buscador={{ valor: p.busqueda, etiqueta: 'Buscar por nombre, número o correo', alCambiar: p.alBuscar }}
        filtros={[
          { id: 'rol', etiqueta: 'Rol', valor: p.filtros.rol, opciones: [{ valor: '', label: 'Rol: todos' }, ...ROLES] },
          { id: 'naturaleza', etiqueta: 'Naturaleza', valor: p.filtros.naturaleza, opciones: [{ valor: '', label: 'Naturaleza: todas' }, ...NATURALEZAS] },
          { id: 'archivados', etiqueta: 'Archivados', valor: p.filtros.archivados ? '1' : '', opciones: [{ valor: '', label: 'Sin archivados' }, { valor: '1', label: 'Con archivados' }] },
        ]}
        alCambiar={(id, v) => p.alFiltrar(id as keyof FiltrosTerceros, v)}
        alLimpiar={p.alLimpiar}
      />

      {p.terceros === null ? (
        <>
          <div className="table-scroll ter-tabla">
            <table className="table">
              {cabecera}
              <tbody>
                <SkeletonFilas filas={6} columnas={6} />
              </tbody>
            </table>
          </div>
          <div className="ter-tarjetas">
            <SkeletonLista n={6} avatar={false} lineas={2} />
          </div>
        </>
      ) : p.terceros.length === 0 ? (
        p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : filtrosActivos(p.filtros) > 0 ? (
          <EstadoVacio
            causa="No hay terceros con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={p.alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio
            causa="Todavía no hay terceros."
            accion={
              p.puedeEditar ? (
                <button type="button" className="btn-ghost" onClick={p.alNuevo}>
                  Nuevo tercero
                </button>
              ) : undefined
            }
          />
        )
      ) : (
        <>
          <p className="small muted">{cuantosTerceros(p.total)}</p>
          <div className="table-scroll ter-tabla">
            <table className="table">
              {cabecera}
              <tbody>
                {p.terceros.map((t) => (
                  <tr
                    key={t.id}
                    className={t.archivado_en ? 'ter-fila row-inactive' : 'ter-fila'}
                    onClick={(e) => {
                      // El enlace del nombre ya navega; aquí, el resto de la fila
                      if (!(e.target as HTMLElement).closest('a')) navigate(`/terceros/${t.id}`)
                    }}
                  >
                    <td>
                      <Link to={`/terceros/${t.id}`}>{t.nombre}</Link>
                      {archivado(t)}
                      {t.nombre_comercial && <div className="small muted">{t.nombre_comercial}</div>}
                    </td>
                    <td className="ter-documento">{documento(t)}</td>
                    <td>{marcas(t) || '—'}</td>
                    <td>{t.municipio ?? '—'}</td>
                    <td>{t.telefono ?? '—'}</td>
                    <td>{t.email ?? '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="ter-tarjetas">
            {p.terceros.map((t) => (
              <li key={t.id} className="ter-tarjeta">
                <div className="ter-tarjeta-linea">
                  <Link to={`/terceros/${t.id}`}>{t.nombre}</Link>
                  <span className="ter-documento small">{documento(t)}</span>
                </div>
                <div className="ter-tarjeta-linea small muted">
                  <span>
                    {marcas(t) || 'Sin rol'}
                    {archivado(t)}
                  </span>
                  <span>{t.municipio}</span>
                </div>
              </li>
            ))}
          </ul>
          {p.terceros.length < p.total && (
            <div className="ter-mas">
              <button type="button" className="btn-ghost" onClick={p.alCargarMas}>
                Cargar más
              </button>
            </div>
          )}
        </>
      )}
    </div>
  )
}

export default function Terceros() {
  const { hasPerm } = useAuth()
  const avisar = useAvisos()
  const navigate = useNavigate()
  const [params, setParams] = useSearchParams()
  const filtros = desdeParametros(params)
  const clave = aParametros(filtros).toString()
  const [busqueda, setBusqueda] = useState(filtros.q)
  // Atrás y Adelante del navegador cambian q sin pasar por el buscador: el campo se
  // resincroniza, salvo cuando la URL trae lo que el propio buscador envió (así no
  // se pisa lo que se está tecleando)
  const qEnviada = useRef(filtros.q)
  useEffect(() => {
    if (filtros.q === qEnviada.current) return
    qEnviada.current = filtros.q
    setBusqueda(filtros.q)
  }, [filtros.q])
  const [terceros, setTerceros] = useState<TerceroConRoles[] | null>(null)
  const [total, setTotal] = useState(0)
  const [error, setError] = useState<string | null>(null)
  const [conteos, setConteos] = useState<Conteos | null>(null)
  const [errorConteos, setErrorConteos] = useState<string | null>(null)
  const [dialogo, setDialogo] = useState<'nuevo' | 'importar' | 'exportar' | null>(null)
  const [recarga, setRecarga] = useState(0)
  const seq = useRef(0)
  const cargandoMas = useRef(false)
  const filtrosActuales = useRef(filtros)
  filtrosActuales.current = filtros
  const puedeEditar = hasPerm('edit_terceros')
  const puedeExportar = hasPerm('exportar_terceros')

  const cambiar = (f: FiltrosTerceros) => setParams(aParametros(f), { replace: true })

  // Búsqueda con espera de 200 ms antes de ir a la URL
  useEffect(() => {
    if (busqueda === filtros.q) return
    const t = setTimeout(() => { qEnviada.current = busqueda; cambiar({ ...filtrosActuales.current, q: busqueda }) }, 200)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [busqueda])

  useEffect(() => {
    const n = ++seq.current
    cargandoMas.current = false
    setTerceros(null)
    setError(null)
    buscarTerceros(filtros, 0, PAGINA).then(
      (r) => {
        if (n !== seq.current) return
        setTerceros(r.filas)
        setTotal(r.total)
      },
      (e) => {
        if (n !== seq.current) return
        setTerceros([])
        setTotal(0)
        setError(traducirError(e))
      },
    )
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [clave, recarga])

  useEffect(() => {
    let vigente = true
    setConteos(null)
    setErrorConteos(null)
    contarTerceros(filtros.archivados).then(
      (c) => {
        if (vigente) setConteos(c)
      },
      (e) => {
        if (vigente) setErrorConteos(traducirError(e))
      },
    )
    return () => {
      vigente = false
    }
  }, [filtros.archivados, recarga])

  function cargarMas() {
    if (cargandoMas.current) return
    cargandoMas.current = true
    const actuales = terceros ?? []
    // Si los filtros cambian antes de la respuesta, la página ya no es de esta lista
    const n = seq.current
    buscarTerceros(filtros, actuales.length, PAGINA).then(
      (r) => {
        if (n !== seq.current) return
        cargandoMas.current = false
        setTerceros([...actuales, ...r.filas])
        setTotal(r.total)
      },
      (e) => {
        if (n !== seq.current) return
        cargandoMas.current = false
        avisar(traducirError(e), 'error')
      },
    )
  }

  return (
    <>
      <TercerosVista
        terceros={terceros}
        total={total}
        conteos={conteos}
        errorConteos={errorConteos}
        filtros={filtros}
        busqueda={busqueda}
        puedeEditar={puedeEditar}
        puedeExportar={puedeExportar}
        error={error}
        alBuscar={setBusqueda}
        alFiltrar={(id, v) => cambiar({ ...filtros, [id]: id === 'archivados' ? v === '1' : v })}
        alLimpiar={() => {
          setBusqueda('')
          cambiar(FILTROS_VACIOS)
        }}
        alReintentar={() => setRecarga((x) => x + 1)}
        alNuevo={() => setDialogo('nuevo')}
        alImportar={() => setDialogo('importar')}
        alExportar={() => setDialogo('exportar')}
        alCargarMas={cargarMas}
      />
      {dialogo === 'nuevo' && puedeEditar && (
        <FormTercero
          tercero={null}
          onClose={() => setDialogo(null)}
          onGuardado={(t) => {
            setDialogo(null)
            avisar('Tercero creado')
            navigate(`/terceros/${t.id}`)
          }}
        />
      )}
      {dialogo === 'importar' && puedeEditar && (
        <Importar
          onClose={() => {
            setDialogo(null)
            setRecarga((x) => x + 1)
          }}
        />
      )}
      {dialogo === 'exportar' && puedeExportar && <Exportar filtros={filtros} total={total} onClose={() => setDialogo(null)} />}
    </>
  )
}

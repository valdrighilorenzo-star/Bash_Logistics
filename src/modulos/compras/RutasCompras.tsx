import { Route, Routes } from 'react-router'
import './compras.css'
import Orden from './paginas/Orden'
import OrdenImprimible from './paginas/OrdenImprimible'
import Ordenes from './paginas/Ordenes'
import Recepcion from './paginas/Recepcion'
import Recepciones from './paginas/Recepciones'

// Rutas relativas a /compras/*
export default function RutasCompras() {
  return (
    <Routes>
      <Route index element={<Ordenes />} />
      <Route path="ordenes/:id" element={<Orden />} />
      <Route path="ordenes/:id/imprimir" element={<OrdenImprimible />} />
      <Route path="recepciones" element={<Recepciones />} />
      <Route path="recepciones/:id" element={<Recepcion />} />
    </Routes>
  )
}

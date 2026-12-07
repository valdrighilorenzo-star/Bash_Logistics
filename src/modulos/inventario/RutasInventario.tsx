import { Route, Routes } from 'react-router'
import './inventario.css'
import Bodegas from './paginas/Bodegas'
import Documento from './paginas/Documento'
import Documentos from './paginas/Documentos'
import Kardex from './paginas/Kardex'
import Lotes from './paginas/Lotes'
import Saldos from './paginas/Saldos'

// Rutas relativas a /inventario/*
export default function RutasInventario() {
  return (
    <Routes>
      <Route index element={<Saldos />} />
      <Route path="productos/:id" element={<Kardex />} />
      <Route path="documentos" element={<Documentos />} />
      <Route path="documentos/:id" element={<Documento />} />
      <Route path="bodegas" element={<Bodegas />} />
      <Route path="lotes" element={<Lotes />} />
    </Routes>
  )
}

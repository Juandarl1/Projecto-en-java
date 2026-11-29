import { useState } from 'react'
import { calculateInvoiceTotal, initialInvoice, normalizeInvoice } from '../../domain/invoice/invoice'
import Field from '../components/Field'
import { money } from '../../shared/formatters'

// Formulario compartido para crear una orden nueva o editar una existente.
export default function InvoiceForm({ invoiceToEdit, onSave, onCancel }) {
  const [invoice, setInvoice] = useState(() => normalizeInvoice(invoiceToEdit || initialInvoice))
  const total = calculateInvoiceTotal(invoice.items)
  const update = (key, value) => setInvoice((current) => ({ ...current, [key]: value }))
  const updateItem = (index, key, value) => setInvoice((current) => ({ ...current, items: current.items.map((item, itemIndex) => itemIndex === index ? { ...item, [key]: value } : item) }))
  // Agrega una línea de servicio o repuesto al detalle de la orden.
  const addItem = (type) => setInvoice((current) => ({ ...current, items: [...current.items, { type, description: '', quantity: 1, unitPrice: 0 }] }))
  const removeItem = (index) => setInvoice((current) => ({ ...current, items: current.items.filter((_, itemIndex) => itemIndex !== index) }))

  // Calcula el total final y entrega la orden al caso de uso superior.
  function submit(event) {
    event.preventDefault()
    onSave({ ...invoice, total, status: invoice.status || 'Pendiente' })
  }

  return <div className="page form-page"><div className="page-heading"><div><button className="back-button" onClick={onCancel}>← Volver a mis órdenes</button><p className="eyebrow">{invoiceToEdit ? 'Editar orden' : 'Nueva orden'}</p><h1>{invoiceToEdit ? 'Actualiza tu servicio' : 'Documenta tu servicio'}</h1><p className="muted">Guarda los datos del cliente, equipo, repuestos y trabajo realizado.</p></div><div className="invoice-number"><span>Número de orden</span><strong>{invoice.invoiceNumber || 'Por asignar al finalizar'}</strong><small>ID: {invoice.id || 'Se generará al guardar'}</small></div></div>
    <form className="invoice-form" onSubmit={submit}><section className="panel form-section"><div className="section-title"><span className="section-number">01</span><div><h3>Datos de la orden</h3><p className="muted">Identifica el documento y cuándo realizaste el servicio.</p></div></div><div className="field-grid three"><Field label="Número de orden" value={invoice.invoiceNumber || 'Se asignará al finalizar'} disabled placeholder="OS-0001" /><Field label="Fecha de emisión" type="date" value={invoice.issueDate} onChange={(value) => update('issueDate', value)} /><Field label="Estado de pago"><select value={invoice.status || 'Pendiente'} onChange={(event) => update('status', event.target.value)}><option>Pendiente</option><option>Pagada</option></select></Field></div></section>
      <section className="panel form-section"><div className="section-title"><span className="section-number">02</span><div><h3>Cliente</h3><p className="muted">Persona o empresa a quien prestaste el servicio.</p></div></div><div className="field-grid two"><Field label="Nombre / razón social" value={invoice.customerName} onChange={(value) => update('customerName', value)} placeholder="Ej. Papelería El Faro" /><Field label="Teléfono" value={invoice.customerPhone} onChange={(value) => update('customerPhone', value)} placeholder="Ej. 300 123 4567" /><Field label="Correo electrónico" value={invoice.customerEmail} onChange={(value) => update('customerEmail', value)} placeholder="cliente@correo.com" /><Field label="Dirección" value={invoice.customerAddress} onChange={(value) => update('customerAddress', value)} placeholder="Dirección del cliente" /></div></section>
      <section className="panel form-section"><div className="section-title"><span className="section-number">03</span><div><h3>Equipo atendido</h3><p className="muted">Registra la referencia y serial para identificar el equipo.</p></div></div><div className="field-grid three"><Field label="Tipo de equipo"><select value={invoice.equipmentType} onChange={(event) => update('equipmentType', event.target.value)}><option>Impresora</option><option>Multifuncional</option><option>Computador</option><option>Otro</option></select></Field><Field label="Marca"><select value={invoice.equipmentBrand} onChange={(event) => update('equipmentBrand', event.target.value)}><option>Epson</option><option>Canon</option><option>HP</option><option>Brother</option><option>Otra</option></select></Field><Field label="Referencia / modelo" value={invoice.equipmentModel} onChange={(value) => update('equipmentModel', value)} placeholder="Ej. Epson L3110" /><Field label="Número de serie" value={invoice.equipmentSerial} onChange={(value) => update('equipmentSerial', value)} placeholder="Serial del equipo" /><div className="field field-wide"><label htmlFor="invoice-diagnosis">Diagnóstico / falla reportada</label><textarea id="invoice-diagnosis" value={invoice.diagnosis} onChange={(event) => update('diagnosis', event.target.value)} placeholder="Ej. No imprime, presenta líneas..." /></div></div></section>
      <section className="panel form-section"><div className="section-title"><span className="section-number">04</span><div><h3>Detalle del servicio</h3><p className="muted">Agrega el servicio realizado y cada repuesto utilizado.</p></div></div><div className="line-items"><div className="line-header"><span>Tipo</span><span>Descripción</span><span>Cant.</span><span>Valor unitario</span><span>Total</span><span /></div>{invoice.items.map((item, index) => {
        const fieldIds = {
          type: `invoice-item-${index}-type`,
          description: `invoice-item-${index}-description`,
          quantity: `invoice-item-${index}-quantity`,
          unitPrice: `invoice-item-${index}-unit-price`,
        }
        return <div className="line-item" key={`${item.type}-${index}`}>
          <label className="visually-hidden" htmlFor={fieldIds.type}>Tipo de línea {index + 1}</label><select id={fieldIds.type} value={item.type} onChange={(event) => updateItem(index, 'type', event.target.value)}><option value="service">Servicio</option><option value="part">Repuesto</option></select>
          <label className="visually-hidden" htmlFor={fieldIds.description}>Descripción de línea {index + 1}</label><input id={fieldIds.description} value={item.description} onChange={(event) => updateItem(index, 'description', event.target.value)} placeholder={item.type === 'part' ? 'Ej. Cabezal de impresión' : 'Ej. Mantenimiento general'} />
          <label className="visually-hidden" htmlFor={fieldIds.quantity}>Cantidad de línea {index + 1}</label><input id={fieldIds.quantity} type="number" min="1" value={item.quantity} onChange={(event) => updateItem(index, 'quantity', event.target.value)} />
          <label className="visually-hidden" htmlFor={fieldIds.unitPrice}>Valor unitario de línea {index + 1}</label><input id={fieldIds.unitPrice} type="number" min="0" value={item.unitPrice} onChange={(event) => updateItem(index, 'unitPrice', event.target.value)} placeholder="0" />
          <strong>{money((Number(item.quantity) || 0) * (Number(item.unitPrice) || 0))}</strong><button type="button" className="remove-line" onClick={() => removeItem(index)} disabled={invoice.items.length === 1} aria-label={`Eliminar línea ${index + 1}`}>×</button>
        </div>
      })}</div><div className="line-actions"><button type="button" className="text-button" onClick={() => addItem('service')}>+ Agregar servicio</button><button type="button" className="text-button" onClick={() => addItem('part')}>+ Agregar repuesto</button></div><div className="total-box"><span>Total de la orden</span><strong>{money(total)}</strong></div></section>
      <section className="panel form-section"><div className="section-title"><span className="section-number">05</span><div><h3>Notas adicionales</h3><p className="muted">Incluye garantía, recomendaciones u observaciones para el cliente.</p></div></div><label className="visually-hidden" htmlFor="invoice-notes">Notas adicionales</label><textarea id="invoice-notes" className="full-textarea" value={invoice.notes} onChange={(event) => update('notes', event.target.value)} placeholder="Ej. Garantía de 30 días sobre el servicio realizado..." /></section>
      <div className="form-actions"><button type="button" className="secondary-button" onClick={onCancel}>Cancelar</button><button className="primary-button" type="submit">{invoiceToEdit ? 'Guardar cambios' : 'Guardar orden'} <span>→</span></button></div>
    </form>
  </div>
}

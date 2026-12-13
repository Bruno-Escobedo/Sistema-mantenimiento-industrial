'use strict';
document.addEventListener('DOMContentLoaded', () => {
  const page = document.body.dataset.page;
  const norm = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\s+/g, ' ').trim();
  const el = (tag, cls, text) => { const e=document.createElement(tag); if(cls)e.className=cls; if(text)e.textContent=text; return e; };
  if (['ordenes','equipos','inventario','reportes','administracion'].includes(page)) {
    document.querySelectorAll('.table-wrap table').forEach(table => {
      if (!table.tHead || !table.tBodies.length) return;
      const body=table.tBodies[0], headers=[...table.tHead.querySelectorAll('th')];
      const rows=[...body.rows].filter(r=>!r.querySelector('.empty-state'));
      if(!rows.length) return;
      const wrap=table.closest('.table-wrap'), bar=el('div','table-toolbar'), search=el('div','table-search'), input=el('input');
      input.type='search';input.placeholder='Buscar registros...';input.setAttribute('aria-label','Buscar registros');
      search.append(el('i','bi bi-search'),input);bar.append(search);
      const filters=[];
      headers.forEach((h,i)=>{
        if(!['estado','estado operativo','prioridad','rol','area','disponibilidad'].includes(norm(h.textContent)))return;
        const sel=el('select','table-filter');sel.setAttribute('aria-label',h.textContent.trim());sel.add(new Option(h.textContent.trim()+': Todos',''));
        const vals=[...new Set(rows.map(r=>r.cells[i]?.textContent.trim().replace(/\s+/g,' ')).filter(Boolean))].sort((a,b)=>a.localeCompare(b,'es',{numeric:true}));
        vals.forEach(v=>sel.add(new Option(v,norm(v))));filters.push([sel,i]);bar.append(sel);
      });
      const reset=el('button','table-reset','Limpiar filtros');reset.type='button';const count=el('span','table-counter');count.setAttribute('aria-live','polite');bar.append(reset,count);
      const noRows=el('tr'), td=el('td','empty-state','No se encontraron registros con estos filtros.');td.colSpan=headers.length;noRows.append(td);body.append(noRows);
      const apply=()=>{let visible=0;rows.forEach(r=>{const match=norm(r.textContent).includes(norm(input.value))&&filters.every(([s,i])=>!s.value||norm(r.cells[i]?.textContent)===s.value);r.hidden=!match;if(match)visible++;});noRows.hidden=visible!==0;count.textContent=`${visible} de ${rows.length} registros`;};
      input.addEventListener('input',apply);filters.forEach(([s])=>s.addEventListener('change',apply));reset.addEventListener('click',()=>{input.value='';filters.forEach(([s])=>s.value='');apply();});wrap.before(bar);apply();
    });
  }
  const head=document.querySelector('.page-head');
  if(head && typeof HTMLDialogElement!=='undefined' && typeof HTMLDialogElement.prototype.showModal==='function') {
    const actions=el('div','module-actions');let index=0;
    const move=(panel,label,primary)=>{
      if(!panel||panel.dataset.dialogoPreparado)return;
      const heading=panel.querySelector('.card-header-meraki'), title=panel.querySelector('.card-title-meraki');if(!heading||!title)return;
      const parent=panel.parentElement;panel.dataset.dialogoPreparado='1';const dialog=el('dialog','meraki-dialog');dialog.id='dialog-'+(++index);title.id=dialog.id+'-title';dialog.setAttribute('aria-labelledby',title.id);
      const open=el('button','btn '+(primary?'btn-meraki-primary':'btn-meraki-outline'),label);open.type='button';open.setAttribute('aria-haspopup','dialog');open.setAttribute('aria-controls',dialog.id);
      const close=el('button','dialog-close','×');close.type='button';close.setAttribute('aria-label','Cerrar ventana');heading.append(close);
      dialog.append(panel);document.body.append(dialog);actions.append(open);open.addEventListener('click',()=>dialog.showModal());close.addEventListener('click',()=>dialog.close());dialog.addEventListener('close',()=>open.focus());
      if(!parent.children.length)parent.hidden=true;
      if(panel.querySelector('.errorlist'))dialog.showModal();
    };
    const forms=[...document.querySelectorAll('.page-wrap form')];
    if(page==='ordenes') [['/abrir/','+ Nueva orden',true],['/asignar/','Asignar técnico',false],['/cerrar/','Cerrar intervención',false]].forEach(([path,label,primary])=>{const f=forms.find(f=>new URL(f.action,location.href).pathname.endsWith(path));if(f)move(f.closest('.surface-card'),label,primary);});
    if(page==='administracion') {forms.forEach(f=>{const action=f.querySelector('input[name="accion"]')?.value;if(action==='crear_usuario'||action==='crear_catalogo')move(f.closest('.surface-card'),action==='crear_usuario'?'+ Nuevo usuario':'+ Nuevo registro',true);});const layout=document.querySelector('.admin-layout');if(layout&&[...layout.children].filter(x=>!x.hidden).length===1)layout.classList.add('single-column');}
    if(actions.children.length)head.append(actions);
  }
  const menu=document.querySelector('.account-menu');if(menu){document.addEventListener('click',e=>{if(!menu.contains(e.target))menu.removeAttribute('open');});document.addEventListener('keydown',e=>{if(e.key==='Escape')menu.removeAttribute('open');});}
});

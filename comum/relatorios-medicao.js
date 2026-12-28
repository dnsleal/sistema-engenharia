// Relatório de Fiscalização (fiscal técnico) e Relatório Final do Gestor do Contrato,
// nos modelos da SMS Cuiabá. Tudo vem da obra, dos responsáveis e do BM; os textos
// podem ser ajustados e ficam em medicoes.dados.rel_fiscal / rel_gestor.
// Requer: formatos.js (F), extenso.js (Extenso), medicao.js (Medicao)
(function () {
  const MESES = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  const E = s => F.esc(s ?? '');
  // **negrito** e quebras de parágrafo no texto editável
  const rico = t => E(t).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>');
  const paragrafos = t => String(t || '').split(/\n\s*\n/).map(p => p.trim()).filter(Boolean)
    .map(p => `<p>${rico(p).replace(/\n/g, '<br>')}</p>`).join('');
  const pct = (a, b) => b ? a / b * 100 : 0;
  const fp = v => F.num(v, 2) + '%';
  const mesAno = c => c ? `${MESES[+c.slice(5, 7) - 1]}/${c.slice(0, 4)}` : '';
  const data = d => d ? F.data(d) : '';

  function periodoTexto(bm) {
    const i = bm.periodo_inicio, f = bm.periodo_fim;
    if (!i && !f) return bm.competencia ? `${MESES[+bm.competencia.slice(5, 7) - 1]} de ${bm.competencia.slice(0, 4)}` : '________';
    if (i && f && i.slice(0, 7) === f.slice(0, 7)) return `${MESES[+f.slice(5, 7) - 1]} de ${f.slice(0, 4)}`;
    return `${data(i)} a ${data(f)}`;
  }

  // contexto comum aos dois relatórios
  function contexto(M, pessoas) {
    const d = M.bm.dados || {}, bm = M.bm;
    // nº do empenho digitado no BM (item 4.1 dos documentos) vale sobre o do cadastro da obra
    const emp = window.Checklist ? Checklist.empenho(M.obra, d.checklist) : M.obra.empenho_numero;
    const o = { ...M.obra, empenho_numero: emp || M.obra.empenho_numero };
    const p = id => (id && pessoas[id]) || null;
    return {
      M, obra: o, bm, dados: d,
      fiscal: p(o.fiscal_id), gestor: p(o.gestor_id), fiscalAdm: p(o.fiscal_adm_id),
      valorBM: M.totalBM, pctBM: pct(M.totais.vb.liquido, M.totais.vc.liquido),
      numero: String(bm.numero)
    };
  }

  // ---------------- Relatório de Fiscalização Técnica de Serviços (modelo 12/2026) ----------------
  const PEQ = new Set(['de', 'da', 'do', 'das', 'dos', 'e', 'em', 'para', 'com', 'a', 'o', 'as', 'os', 'por', 'no', 'na', 'nos', 'nas']);
  // "ADMINISTRAÇÃO LOCAL DE OBRA" → "Administração Local de Obra" (siglas curtas ficam: CEB, PVC…)
  function titulo(t) {
    t = String(t || '').trim();
    const letras = t.replace(/[^A-Za-zÀ-ÿ]/g, '');
    if (!letras || letras !== letras.toUpperCase()) return t;
    return t.toLowerCase().split(/(\s+)/).map((w, k) => /^\s+$/.test(w) ? w
      : (k && PEQ.has(w)) ? w : w.charAt(0).toUpperCase() + w.slice(1)).join('');
  }
  const brl = v => 'R$ ' + F.num(v || 0, 2);
  const pc = v => F.num(v || 0, 2) + '%';
  // dados herdados do BM anterior (preposto, vínculo, vigência) quando este BM ainda não tem
  function herdadoFiscal(c, k) {
    const r = c.dados.rel_fiscal || {};
    if (r[k]) return r[k];
    const ant = (c.M.medicoes || []).filter(m => m.numero < c.bm.numero).sort((a, b) => b.numero - a.numero);
    for (const m of ant) { const v = m.dados && m.dados.rel_fiscal && m.dados.rel_fiscal[k]; if (v) return v; }
    return '';
  }
  function mesAvaliacao(bm) {
    if (bm.competencia) return bm.competencia.slice(5, 7) + '/' + bm.competencia.slice(0, 4);
    const d = bm.periodo_fim || bm.periodo_inicio;
    return d ? d.slice(5, 7) + '/' + d.slice(0, 4) : '__/____';
  }
  function textoExecucaoPadrao(c) {
    const M = c.M, T = M.totais, n = Number(c.bm.numero);
    const vinc = herdadoFiscal(c, 'vinculo');
    const feitas = M.etapas.filter(e => e.vb > 0.004);
    const lista = feitas.map(e => `${titulo(e.descricao)} (${brl(e.vb)})`);
    const listaTxt = lista.length > 1 ? lista.slice(0, -1).join(', ') + ' e ' + lista[lista.length - 1] : (lista[0] || '');
    const pAcum = pct(T.vacum.liquido, T.vc.liquido), pSaldo = pct(T.vsaldo.liquido, T.vc.liquido);
    const top = M.etapas.filter(e => e.vc > 0 && e.vacum > 0.004)
      .map(e => ({ d: titulo(e.descricao), p: e.vacum / e.vc * 100 })).sort((a, b) => b.p - a.p).slice(0, 3);
    const topTxt = top.length ? (top.length > 1 ? top.slice(0, -1).map(t => `${t.d} (${pc(t.p)})`).join(', ') + ' e ' : '')
      + `${top[top.length - 1].d} (${pc(top[top.length - 1].p)})` : '';
    let t = `Os serviços foram executados no período de ${periodoTexto(c.bm)}, conforme a planilha orçamentária, os projetos e as especificações ${vinc ? `vinculados ao ${vinc}` : 'do contrato'}, e foram aferidos pela fiscalização no Boletim de Medição nº ${String(n).padStart(2, '0')} (${n}ª medição).`;
    if (lista.length) t += `\nNesta medição foram executados os seguintes serviços: ${listaTxt}, totalizando ${brl(T.vb.bruto)}.`;
    t += M.desconto
      ? ` Aplicado o desconto contratual de ${F.num(M.desconto, 2)}% (${brl(T.vb.desconto)}), o valor da medição é de ${brl(T.vb.liquido)} (${Extenso.reais(T.vb.liquido)}), equivalente a ${pc(c.pctBM)} do valor contratado.`
      : ` O valor da medição é de ${brl(T.vb.liquido)} (${Extenso.reais(T.vb.liquido)}), equivalente a ${pc(c.pctBM)} do valor contratado.`;
    if (M.reajuste) t += ` Acrescido o reajuste de ${F.num(c.bm.reajuste_pct, 2)}% (${brl(M.reajuste)}), o valor desta medição é de ${brl(c.valorBM)} (${Extenso.reais(c.valorBM)}).`;
    t += `\nCom esta medição, o valor acumulado executado passa a ${brl(T.vacum.liquido)}, correspondente a ${pc(pAcum)} do valor do contrato${M.desconto ? ' com desconto' : ''} (${brl(T.vc.liquido)}), restando saldo contratual de ${brl(T.vsaldo.liquido)} (${pc(pSaldo)}).`;
    if (topTxt) t += ` ${top.length > 1 ? 'Os itens com maior avanço acumulado são' : 'O item com maior avanço acumulado é'} ${topTxt}.`;
    return t;
  }
  const OCORRENCIAS_PADRAO = 'Não foram registradas, no período, ocorrências que demandassem notificação ou outras providências junto à contratada. Os serviços medidos foram conferidos pela fiscalização e correspondem ao executado.';
  function textoResultadosPadrao(c) {
    const T = c.M.totais, pAcum = pct(T.vacum.liquido, T.vc.liquido);
    const obra = c.obra.nome || 'obra';
    return `Não há pendências a sanar referentes aos serviços medidos no período. A contratada vem cumprindo as obrigações pactuadas no contrato, e a obra segue em andamento, com ${pc(pAcum)} do valor contratado executado até esta medição. Manifesto interesse na manutenção do contrato, necessário à conclusão ${/^(a|o)\s/i.test(obra) ? 'd' + obra : 'da obra ' + obra}.`;
  }
  const CONCLUSAO_FISCAL_PADRAO = 'Na função de Fiscal Técnico deste contrato, considerando os aspectos em que é possível à Administração empreender a fiscalização técnica, CONCLUO pela regularidade da atuação da empresa no que tange ao cumprimento de suas obrigações com relação ao objeto do contrato e de acordo com o termo de referência, edital e seus anexos o que o faço na forma do § 3º do art. 8º da Lei nº 14.133 e do Decreto Municipal 10.070/2024.';
  // compatibilidade com chamadas antigas
  function textoFiscalPadrao(c) { return textoExecucaoPadrao(c); }

  function htmlFiscal(c, timbre) {
    const o = c.obra, bm = c.bm, r = c.dados.rel_fiscal || {};
    const vi = r.vig_ini || herdadoFiscal(c, 'vig_ini') || o.data_inicio, vf = r.vig_fim || herdadoFiscal(c, 'vig_fim') || o.termino_vigente;
    const preposto = herdadoFiscal(c, 'preposto');
    const objeto = (o.objeto || o.nome || '').replace(/\.\s*$/, '');
    const local = o.endereco && !objeto.toUpperCase().includes(o.endereco.toUpperCase().slice(0, 12)) ? `, localizada na ${o.endereco}` : '';
    const linhas = t => String(t || '').split(/\n+/).map(x => x.trim()).filter(Boolean).map(x => `<p>${rico(x)}</p>`).join('');
    const nfs = (r.nfs && r.nfs.length ? r.nfs : [{ numero: bm.nf_numero, data: bm.nf_data, valor: bm.nf_valor }])
      .filter(x => x.numero || x.data || x.valor != null);
    const quem = c.fiscal;
    const cargo = `${(quem && quem.cargo) || 'Fiscal Técnico do Contrato'} nº ${o.num_contrato || '________'}`;
    return `<div class="rm folha fiscal2">
      ${timbre && !r.semTimbre ? `<div class="timbre"><img src="${timbre}" alt="Prefeitura de Cuiabá — Secretaria de Saúde"></div>` : ''}
      <table class="g rf">
        <tr class="verde"><td colspan="2">RELATÓRIO DE FISCALIZAÇÃO TÉCNICA DE SERVIÇOS<div class="sub">Preenchimento pelo Fiscal Técnico do Contrato</div></td></tr>
        <tr><td>Contrato nº ${E(o.num_contrato || '________')}</td><td>Vigência do Contrato: ${vi ? data(vi) : '__/__/____'} a ${vf ? data(vf) : '__/__/____'}</td></tr>
        <tr><td colspan="2">Contratada: ${E(o.contratada || '________')}${o.cnpj_contratada ? ' – CNPJ ' + E(o.cnpj_contratada) : ''}</td></tr>
        <tr><td colspan="2" class="just">Objeto do Contrato: ${E(objeto + local)}.</td></tr>
        <tr><td colspan="2">Preposto/Representante da Contratada: ${E(preposto || '________')}</td></tr>
        <tr><td colspan="2">Mês/Ano de avaliação: ${E(r.mes || mesAvaliacao(bm))}</td></tr>
        <tr><td colspan="2" class="sec">1. Da execução:</td></tr>
        <tr><td colspan="2" class="just txt">${linhas(r.execucao || textoExecucaoPadrao(c))}</td></tr>
        <tr><td colspan="2" class="sec">2. Ocorrências e as respectivas providências:</td></tr>
        <tr><td colspan="2" class="just txt">${linhas(r.ocorrencias || OCORRENCIAS_PADRAO)}</td></tr>
        <tr><td colspan="2" class="sec">3. Cronograma de desembolso - Pagamento de notas fiscais/faturas</td></tr>
        <tr><td colspan="2" style="padding:0">
          <table class="nf"><tr><th>Nº NOTA FISCAL</th><th>DATA DA NOTA FISCAL</th><th>VALOR TOTAL</th></tr>
          ${nfs.length ? nfs.map(x => `<tr><td>${E(x.numero || '')}</td><td>${x.data ? data(x.data) : ''}</td><td>${x.valor != null && x.valor !== '' ? brl(x.valor) : ''}</td></tr>`).join('')
            : '<tr><td>&nbsp;</td><td></td><td></td></tr>'}</table></td></tr>
        <tr><td colspan="2" class="sec">4. Dos resultados:</td></tr>
        <tr><td colspan="2" class="just txt">${linhas(r.resultados || textoResultadosPadrao(c))}</td></tr>
        <tr class="secao"><td colspan="2">CONCLUSÃO</td></tr>
        <tr><td colspan="2" class="just concl">${linhas(r.conclusao || CONCLUSAO_FISCAL_PADRAO)}
          <p class="dt">Cuiabá, ${bm.data_relatorio ? dataExtenso(bm.data_relatorio) : '____ de __________ de ______'}.</p>
          <div class="ass2">
            <div>_________________________________</div>
            ${quem ? `<div><b>${E(quem.nome)}</b></div>` : '<div><i>Fiscal técnico não definido na obra</i></div>'}
            <div>${E(cargo)}</div>
            ${quem && quem.unidade ? `<div>Unidade: ${E(quem.unidade)}</div>` : ''}
            ${quem && quem.portaria ? `<div>${E(quem.portaria)}</div>` : ''}
          </div></td></tr>
      </table>
      ${r.comTabela ? tabelaBoletim(c) : ''}
    </div>`;
  }

  function tabelaBoletim(c) {
    const M = c.M, T = M.totais, tot = T.vc.bruto;
    const linhas = M.etapas.map(e => `<tr><td class="c">${E(e.item)}</td><td>${E(e.descricao)}</td>
      <td class="n">${F.num(e.vc, 2)}</td><td class="n">${fp(pct(e.vc, tot))}</td>
      <td class="n">${F.num(e.vb, 2)}</td><td class="n">${fp(pct(e.vb, e.vc))}</td>
      <td class="n">${F.num(e.vacum, 2)}</td><td class="n">${fp(pct(e.vacum, e.vc))}</td>
      <td class="n">${F.num(e.vsaldo, 2)}</td><td class="n">${fp(pct(e.vsaldo, e.vc))}</td></tr>`).join('');
    const linhaTot = (rot, k, cls = '') => `<tr class="${cls}"><td colspan="2">${rot}</td>
      <td class="n">${F.num(T.vc[k], 2)}</td><td class="n">${k === 'bruto' ? '100,00%' : ''}</td>
      <td class="n">${F.num(T.vb[k], 2)}</td><td class="n">${fp(pct(T.vb[k], T.vc[k]))}</td>
      <td class="n">${F.num(T.vacum[k], 2)}</td><td class="n">${fp(pct(T.vacum[k], T.vc[k]))}</td>
      <td class="n">${F.num(T.vsaldo[k], 2)}</td><td class="n">${fp(pct(T.vsaldo[k], T.vc[k]))}</td></tr>`;
    return `<table class="bol">
      <tr class="tit"><td colspan="10">BOLETIM ${E(c.numero)}ª MEDIÇÃO DO CONTRATO</td></tr>
      <tr class="cab"><td>ITEM</td><td>DESCRIÇÃO / ETAPA</td><td>VALOR CONTRATO (R$)</td><td>%</td><td>MEDIÇÃO DO MÊS (R$)</td><td>%</td><td>ACUMULADO GERAL (R$)</td><td>%</td><td>SALDO DO CONTRATO (R$)</td><td>%</td></tr>
      ${linhas}
      ${linhaTot('TOTAL', 'bruto', 'tot')}
      ${M.desconto ? `<tr><td colspan="2">DESCONTO DO CONTRATO (${F.num(M.desconto, 2)}%)</td><td class="n">${F.num(T.vc.desconto, 2)}</td><td></td><td class="n">${F.num(T.vb.desconto, 2)}</td><td></td><td class="n">${F.num(T.vacum.desconto, 2)}</td><td></td><td class="n">${F.num(T.vsaldo.desconto, 2)}</td><td></td></tr>
      ${linhaTot('TOTAL COM DESCONTO', 'liquido', 'tot')}` : ''}
      ${M.reajuste ? `<tr><td colspan="4">REAJUSTE DESTA MEDIÇÃO (${F.num(M.bm.reajuste_pct, 2)}%)</td><td class="n">${F.num(M.reajuste, 2)}</td><td colspan="5"></td></tr>` : ''}
      <tr class="tot"><td colspan="4">VALOR DESTA MEDIÇÃO</td><td class="n">${F.num(c.valorBM, 2)}</td><td colspan="5">${E(Extenso.maiuscula(Extenso.reais(c.valorBM)))}</td></tr>
    </table>`;
  }

  function assinatura(p, funcao, extra) {
    if (!p) return `<div class="assin"><div class="linha"></div><div><i>Responsável não definido na obra</i></div></div>`;
    return `<div class="assin"><div class="linha"></div>
      <div><b>${E(p.nome)}</b></div><div>${E(funcao)}</div>${extra || ''}
      ${p.unidade ? `<div>Unidade: ${E(p.unidade)}</div>` : ''}${p.portaria ? `<div>${E(p.portaria)}</div>` : ''}
      <div class="ass-el">(Assinado eletronicamente)</div></div>`;
  }

  // ---------------- CI de encaminhamento da medição (checklist 1.1) ----------------
  const CI_DE = 'Coordenadoria Técnica de Obras - CTO/SMS\nDiretoria de Patrimônio, Obras e Serviços – DPOS/SMS';
  const CI_PARA = 'Diretoria de Aquisições e Contratos - SMS';
  function ciReferente(o) {
    let t = (o.objeto || o.nome || '').replace(/\.\s*$/, '').trim();
    if (!t) return '________';
    const letras = t.replace(/[^A-Za-zÀ-ÿ]/g, '');
    if (letras && letras === letras.toUpperCase()) t = t.toLowerCase();          // objeto todo em maiúsculas
    else if (!/^[A-ZÀ-Ý]{2}/.test(t)) t = t.charAt(0).toLowerCase() + t.slice(1);   // não mexe em sigla (CMEI, UBS…)
    if (/^(aos?|à|às)\s/i.test(t)) return t;
    if (/^serviços?\b/i.test(t)) return 'aos ' + t;
    if (/^(obra|reforma|construção|ampliação|manutenção)\b/i.test(t)) return 'à ' + t;
    return 'aos serviços de ' + t;
  }
  function textoCIPadrao(c) {
    const o = c.obra, ci = c.dados.ci || {};
    return `Prezados (as),

Cumprimentando-a cordialmente, servimo-nos do presente expediente para encaminhar a Vossa Senhoria a ${c.numero}ª Medição contratual da empresa **${o.contratada || '________'}** no valor de **R$ ${F.num(c.valorBM, 2)}** (${Extenso.maiuscula(Extenso.reais(c.valorBM))}), referente ${ci.referente || ciReferente(o)}.

Permaneço à disposição.

Atenciosamente,`;
  }
  function dataExtenso(d) {
    return d ? new Date(d + 'T12:00').toLocaleDateString('pt-BR', { day: 'numeric', month: 'long', year: 'numeric' }) : '____ de __________ de ______';
  }

  function htmlCI(c, timbre, marca) {
    const o = c.obra, ci = c.dados.ci || {};
    const papel = ci.assinante || 'gestor';
    const quem = { gestor: c.gestor, fiscal: c.fiscal, fiscal_adm: c.fiscalAdm }[papel];
    const cargoPadrao = { gestor: 'Gestor do contrato', fiscal: 'Fiscal técnico do contrato', fiscal_adm: 'Fiscal administrativo do contrato' }[papel];
    const assunto = ci.assunto || `Medição – ${o.contratada || '________'}`;
    const de = String(ci.de || CI_DE).split('\n').map(E).join('<br>');
    const texto = ci.texto || textoCIPadrao(c);
    const corpo = String(texto).split(/\n\s*\n/).map(p => p.trim()).filter(Boolean)
      .map(p => `<p class="${/^(Prezad|Atenciosamente|Permaneço)/i.test(p) ? 'ci-curto' : ''}">${rico(p).replace(/\n/g, '<br>')}</p>`).join('');
    return `<div class="rm folha ci">
      ${marca ? `<img class="ci-marca" src="${marca}" alt="">` : ''}
      ${timbre ? `<div class="timbre"><img src="${timbre}" alt="Prefeitura de Cuiabá — Secretaria de Saúde"></div>` : ''}
      <table class="ci-cab">
        <tr><td colspan="2" class="ci-tit">COMUNICAÇÃO INTERNA</td></tr>
        <tr><td colspan="2"><b>CI</b> nº ${E(ci.numero || '____/CTO/SMS/' + new Date().getFullYear())}</td></tr>
        <tr><td><b>DATA:</b> ${E(dataExtenso(ci.data || c.bm.data_relatorio))}</td><td class="ci-cinza">PRAZO: ${E(ci.prazo || 'INAPLICÁVEL')}</td></tr>
        <tr><td colspan="2"><b>DE:</b> ${de}</td></tr>
        <tr><td colspan="2"><b>PARA:</b> ${E(ci.para || CI_PARA)}</td></tr>
        <tr><td colspan="2"><b>ASSUNTO:</b> ${E(assunto)}</td></tr>
      </table>
      <div class="ci-corpo">${corpo}</div>
      <div class="ci-assin">
        ${quem ? `<div>${E(quem.nome)}</div><div>${E(quem.cargo || cargoPadrao)}</div>` : '<div><i>Responsável não definido na obra</i></div>'}
        <div class="ass-el">(Assinado eletronicamente)</div>
      </div>
      <div class="ci-rod">cuiaba.mt.gov.br</div>
    </div>`;
  }

  // ---------------- Declaração de saldo orçamentário (checklist 2.3) ----------------
  const DECLARACAO_PADRAO = `DECLARAMOS, para os devidos fins, especialmente em atendimento ao disposto na Lei nº 14.133/2021 e suas alterações posteriores, a existência de previsão dos recursos orçamentários para assegurar o pagamento das despesas relacionadas ao objeto indicado acima, consoante a disponibilidade de dotação orçamentária para tal finalidade.`;
  const ASSINANTES = [['gestor', 'Gestor do Contrato'], ['fiscal', 'Fiscal Técnico do Contrato'], ['fiscal_adm', 'Fiscal Administrativo do Contrato']];

  function htmlSaldo(c, timbre) {
    const o = c.obra, d = c.dados.decl_saldo || {};
    const papel = d.assinante || 'gestor';
    const quem = { gestor: c.gestor, fiscal: c.fiscal, fiscal_adm: c.fiscalAdm }[papel];
    const cargoPadrao = (ASSINANTES.find(a => a[0] === papel) || [])[1] || 'Gestor do Contrato';
    const cargo = `${(quem && quem.cargo) || cargoPadrao} nº ${o.num_contrato || '________'}`;
    const texto = d.texto || DECLARACAO_PADRAO;
    return `<div class="rm folha saldo">
      ${timbre ? `<div class="timbre"><img src="${timbre}" alt="Prefeitura de Cuiabá — Secretaria de Saúde"></div>` : ''}
      <h1>DECLARAÇÃO DA EXISTÊNCIA DE SALDO ORÇAMENTÁRIO</h1>
      <p class="ds-l"><b>Empresa Contratada:</b> ${E(o.contratada || '________')}</p>
      <p class="ds-l just"><b>Objeto do Contrato:</b> “${E((o.objeto || o.nome || '').replace(/\.\s*$/, ''))}”.</p>
      <ul class="ds-b">
        <li><b>CONTRATO Nº:</b> ${E(o.num_contrato || '________')}${o.contratada ? ' — ' + E(o.contratada) : ''}</li>
        <li><b>Nº EMPENHO:</b> ${E(o.empenho_numero || '________')}</li>
      </ul>
      <div class="texto">${paragrafos(texto)}</div>
      ${c.bm.data_relatorio ? `<p class="data">Cuiabá-MT, ${new Date(c.bm.data_relatorio + 'T12:00').toLocaleDateString('pt-BR', { day: 'numeric', month: 'long', year: 'numeric' })}.</p>` : ''}
      ${assinatura(quem, cargo).replace('<div><b>', '<div>Nome do servidor: <b>')}
    </div>`;
  }

  // ---------------- Relatório do Gestor ----------------
  const CONCLUSAO_PADRAO = `Na função de Gestor deste contrato, o que o faço na forma do § 3º do art. 8º da Lei nº 14.133 e do Decreto Municipal 10.070/2024, **CONCLUO E APROVO A FISCALIZAÇÃO** e declaro que os relatórios da fiscalização técnica e administrativa foram por mim analisados e que, a eles foram anexados todos os documentos necessários para comprovação da execução do objeto da contratação e das obrigações fiscais e trabalhistas.

Segue para a {destino} contendo os seguintes documentos:

a) Relatório da fiscalização técnica de serviços e documentos que fazem parte deste;
b) Relatório da fiscalização administrativa de serviços e documentos que fazem parte deste;
c) Cópia da Nota Fiscal devidamente atestada;`;
  const ANEXADOS = [
    ['tecnica', 'Relatório da fiscalização técnica de serviços e todos os documentos citados neste relatório?', 'sim'],
    ['administrativa', 'Relatório da fiscalização administrativa de serviços e todos os documentos citados neste relatório?', 'nao'],
    ['nf', 'Nota Fiscal devidamente conferida?', 'sim']
  ];
  const naoAplica = v => (v == null || v === '') ? 'não se aplica' : v;

  function htmlGestor(c, timbre) {
    const o = c.obra, bm = c.bm, r = c.dados.rel_gestor || {};
    const an = { ...Object.fromEntries(ANEXADOS.map(a => [a[0], a[2]])), ...(r.anexados || {}) };
    const conclusao = (r.conclusao || CONCLUSAO_PADRAO).replace('{destino}', r.destino || 'Diretoria de Aquisições e Contratos/SAG');
    const rs = v => v == null ? '' : 'R$ ' + F.num(v, 2);
    const cel = (rot, val, extra = '') => `<td ${extra}>${rot} ${val}</td>`;
    return `<div class="rm folha gestor">
      ${timbre ? `<div class="timbre"><img src="${timbre}" alt="Prefeitura de Cuiabá — Secretaria de Saúde"></div>` : ''}
      <table class="g">
        <tr class="verde"><td colspan="4">RELATÓRIO FINAL DO GESTOR DO CONTRATO COM RECEBIMENTO DEFINITIVO</td></tr>
        <tr>${cel('Processo:', E(bm.processo_pagamento || o.processo_siged || ''), 'colspan="2"')}${cel('Nº do contrato:', E(o.num_contrato || ''), 'colspan="2"')}</tr>
        <tr><td colspan="4" class="just">Objeto do contrato: "${E(o.objeto || o.nome)}"</td></tr>
        <tr><td colspan="4" class="c">Razão Social da Contratada: ${E(o.contratada || '')}</td></tr>
        <tr><td class="c">Mês de Competência:<br><b>${E(mesAno(bm.competencia))}</b></td><td class="c">CNPJ: ${E(o.cnpj_contratada || '')}</td><td colspan="2" class="c">Vigência: ${data(o.termino_vigente)}</td></tr>
        <tr><td colspan="2" class="c">Nº do Empenho: ${E(o.empenho_numero || '')}</td><td colspan="2" class="c">Saldo do Empenho: <b>${rs(o.empenho_saldo)}</b></td></tr>
        <tr class="secao"><td colspan="4">DADOS DO FATURAMENTO e VALOR MENSAL CONTRATADO X VALOR DA FATURA</td></tr>
        <tr><td class="c">Valor Contratado: ${rs(o.valor_contrato)}</td><td class="c">Aferição do IMR em %: ${bm.imr_pct == null ? 'não se aplica' : F.num(bm.imr_pct, 2)}</td><td class="c">Glosas: ${rs(bm.glosa === 'nao' ? 0 : (bm.glosa_valor || 0))}</td><td class="c">Valor da Fatura: ${rs(bm.nf_valor)}</td></tr>
        <tr class="secao"><td colspan="4">DADOS DA NOTA FISCAL</td></tr>
        <tr><td class="c">Nº da NF:<br>${E(bm.nf_numero || '')}</td><td class="c">Data de emissão da NF:<br><b>${data(bm.nf_data)}</b></td><td class="c">Valor Mensal Contratado: ${E(r.valor_mensal || 'não se aplica')}</td><td class="c">Valor da NF: <b>${rs(bm.nf_valor)}</b></td></tr>
        <tr class="secao"><td colspan="4">RETENÇÕES</td></tr>
        <tr><td colspan="2">Valor de Retenção para conta vinculada: ${E(naoAplica(bm.retencao_vinculada))}</td><td colspan="2">Valor a ser retido para pagamento de direito ao terceirizado: ${E(naoAplica(bm.retencao_terceirizado))}</td></tr>
        <tr><td colspan="4">Outros valores a serem retidos: ${E(naoAplica(bm.outras_retencoes))}</td></tr>
      </table>
      <table class="g anex">
        <tr class="secao"><td>Foram anexados à fiscalização?</td><td class="x">Sim</td><td class="x">Não</td></tr>
        ${ANEXADOS.map(([k, t]) => `<tr><td>${E(t)}</td><td class="x">${an[k] === 'sim' ? 'X' : ''}</td><td class="x">${an[k] === 'nao' ? 'X' : ''}</td></tr>`).join('')}
        <tr class="secao"><td colspan="3">CONCLUSÃO</td></tr>
        <tr><td colspan="3" class="concl">${paragrafos(conclusao)}
          ${assinatura(c.gestor, `${(c.gestor && c.gestor.cargo) || 'Gestor do Contrato'} nº ${o.num_contrato || ''}`).replace('<div><b>', '<div>Nome do servidor: <b>')}</td></tr>
      </table>
    </div>`;
  }

  // estilo dos dois documentos (tela e impressão)
  const CSS = `
  .rm { font-family: Arial, Helvetica, sans-serif; color: #111; font-size: 11pt; line-height: 1.45; background: #fff; }
  .rm.folha { width: 210mm; min-height: 297mm; padding: 14mm 18mm; margin: 0 auto; box-sizing: border-box; }
  .rm .timbre { text-align: center; margin-bottom: 10px; } .rm .timbre img { height: 58px; }
  .rm h1 { text-align: center; font-size: 13pt; margin: 8px 0 16px; }
  .rm .texto p { text-indent: 2.5cm; text-align: justify; margin: 0 0 10px; }
  .rm table { border-collapse: collapse; width: 100%; }
  .rm table.bol { font-size: 6.6pt; line-height: 1.2; margin: 10px 0 16px; }
  .rm table.bol td { border: 1px solid #333; padding: 2px 3px; }
  .rm table.bol tr.tit td { text-align: center; font-weight: 700; background: #d9e2f3; }
  .rm table.bol tr.cab td { text-align: center; font-weight: 700; background: #f2f2f2; }
  .rm table.bol tr.tot td { font-weight: 700; background: #f2f2f2; }
  .rm td.n { text-align: right; white-space: nowrap; } .rm td.c { text-align: center; }
  .rm .data { text-align: right; margin: 6px 0 0; }
  .rm.saldo h1 { margin-bottom: 26px; text-decoration: underline; }
  .rm.ci { position: relative; overflow: hidden; display: flex; flex-direction: column; }
  .rm.ci > * { position: relative; }
  .rm.ci .ci-marca { position: absolute; left: 50%; top: 52%; width: 62%; transform: translate(-50%, -50%); opacity: .07; pointer-events: none; }
  .rm table.ci-cab td { border: 1px solid #333; padding: 3px 6px; font-size: 10.5pt; }
  .rm table.ci-cab td.ci-tit { text-align: center; font-weight: 700; }
  .rm table.ci-cab td.ci-cinza { background: #d9d9d9; width: 48%; }
  .rm .ci-corpo { margin-top: 22px; }
  .rm .ci-corpo p { text-align: justify; text-indent: 1.25cm; margin: 0 0 10px; line-height: 1.6; }
  .rm .ci-corpo p.ci-curto { text-indent: 1.25cm; }
  .rm .ci-assin { text-align: center; margin-top: 46px; line-height: 1.3; }
  .rm .ci-assin .ass-el { font-style: italic; font-size: 9.5pt; }
  .rm .ci-rod { margin-top: auto; padding-top: 30px; text-align: right; color: #0b7a3e; font-size: 9pt; }
  .rm .ds-l { margin: 0 0 12px; } .rm .ds-l.just { text-align: justify; }
  .rm ul.ds-b { margin: 18px 0 22px 10px; padding: 0; list-style: none; }
  .rm ul.ds-b li { margin: 6px 0; }
  .rm ul.ds-b li::before { content: '●'; font-size: 8pt; margin-right: 8px; vertical-align: 1px; }
  .rm.saldo .assin { margin-top: 60px; }
  .rm .assin { text-align: center; margin-top: 34px; line-height: 1.35; break-inside: avoid; }
  .rm .assin .linha { width: 60%; margin: 0 auto 4px; border-top: 1px solid #111; }
  .rm .assin .ass-el { font-style: italic; }
  .rm.gestor { font-size: 9.5pt; }
  .rm table.g td { border: 1px solid #333; padding: 5px 7px; vertical-align: middle; }
  .rm.fiscal2 { font-family: Calibri, Carlito, Arial, sans-serif; font-size: 10pt; line-height: 1.35; }
  .rm table.rf tr.verde td { background: #00b050; font-size: 13pt; padding: 7px 6px 5px; }
  .rm table.rf tr.verde .sub { font-size: 8pt; font-weight: 700; margin-top: 3px; }
  .rm table.rf td { padding: 4px 6px; }
  .rm table.rf td.txt p { margin: 0; } .rm table.rf td.concl p { margin: 0 0 6px; }
  .rm table.rf td.sec { font-weight: 400; }
  .rm table.rf td.concl .dt { margin-top: 10px; }
  .rm table.rf .ass2 { margin-top: 26px; line-height: 1.3; }
  .rm table.nf { width: 100%; border-collapse: collapse; }
  .rm table.nf th, .rm table.nf td { border: 0; border-right: 1px solid #333; border-bottom: 1px solid #333; padding: 4px 6px; text-align: center; font-size: 9.5pt; }
  .rm table.nf th { font-weight: 700; } .rm table.nf tr:last-child td { border-bottom: 0; } .rm table.nf th:last-child, .rm table.nf td:last-child { border-right: 0; }
  .rm table.g tr.verde td { background: #0b9447; color: #fff; text-align: center; font-weight: 700; font-size: 11pt; padding: 10px; }
  .rm table.g tr.secao td { text-align: center; font-weight: 700; }
  .rm table.g td.just { text-align: justify; }
  .rm table.anex { margin-top: 6px; } .rm table.anex td.x { width: 13%; text-align: center; font-weight: 700; }
  .rm table.anex td.concl p { text-align: justify; margin: 0 0 8px; }
  .rm table.anex td.concl .assin { margin-top: 26px; text-align: left; } .rm table.anex td.concl .assin .linha { margin: 0 0 4px; width: 55%; }
  `;

  window.RelMedicao = { contexto, textoFiscalPadrao, textoExecucaoPadrao, textoResultadosPadrao, OCORRENCIAS_PADRAO, CONCLUSAO_FISCAL_PADRAO, herdadoFiscal, mesAvaliacao, htmlFiscal, htmlGestor, htmlSaldo, htmlCI, textoCIPadrao, ciReferente, CI_DE, CI_PARA, CSS, CONCLUSAO_PADRAO, DECLARACAO_PADRAO, ANEXADOS, ASSINANTES, periodoTexto };
})();

# Sistema Integrado de Engenharia — como instalar e usar

**Módulos:** Central de Monitoramento · Obras e Medição · Orçamento e Auditoria SINAPI
**Autor:** Eng. Civil Diego Leal — CREA-MT 37420 (veja `LICENCA.md`)

## Do que você precisa

- Uma conta no **GitHub** (github.com) — gratuita. É onde o site fica publicado.
- Uma conta no **Supabase** (supabase.com) — gratuita. É onde ficam seus dados e arquivos.
- O **Claude** com as conexões do **GitHub** e do **Supabase** ativas
  (Configurações → Conectores).

## Instalação (uns 15 minutos)

1. Abra uma conversa nova no Claude.
2. Anexe o arquivo **`Kit_Sistema_Engenharia.zip`**.
3. Escreva: **"Instale este sistema seguindo o INSTALAR.md do kit."**
4. Responda às perguntas do Claude (seu nome, registro profissional, usuário do GitHub).
5. Em dois momentos o Claude vai pedir uma ação sua, com o passo a passo:
   - **enviar os arquivos do site** para o seu repositório no GitHub (arrastar a pasta na página
     do GitHub, ou criar a partir do modelo do autor, se você tiver o link);
   - **ajustar o endereço do site** no painel do Supabase.
6. No final, abra o endereço do sistema e crie sua conta de acesso.

Pronto: o sistema fica no endereço `https://<seu-usuario>.github.io/<repositorio>/`,
com os seus dados só seus (cada login vê apenas o que cadastrou).

## Uso no dia a dia

- **Central:** lista das obras, prazos, saldos e alertas.
- **Obra:** cadastro do contrato, responsáveis (fiscal, gestor), importação do orçamento,
  aditivos e notificações à contratada.
- **Boletim de medição:** quantidades (ou importação da planilha da contratada), documentos,
  checklist, fotos, CI de encaminhamento, declaração de saldo, relatórios do fiscal e do gestor
  e a **medição completa** em PDF único ou em .zip.
- **Orçamento / Auditoria:** orçamento com base SINAPI-MT e auditoria de planilhas.
- **Backup:** cópia completa dos seus dados (.json e .xlsx). Faça de vez em quando.

## Bom saber

- **Plano gratuito do Supabase pausa sem uso.** O kit já instala um agendamento diário
  que evita isso. Se um dia o login disser que o servidor está em pausa: entre em
  supabase.com/dashboard → seu projeto → **Restore project**, e espere uns 3 minutos.
- **Esqueceu a senha?** Na tela de entrada, use **"Esqueci a senha"**.
- **Atualizações:** quando o autor enviar um kit novo, peça ao Claude:
  *"Atualize meu sistema com este kit novo, mantendo meu config.js"*. Seus dados não mudam.
- **O rodapé de autoria** faz parte da licença e não pode ser retirado.

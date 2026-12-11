# Torneios de Tênis de Mesa

Site para organizar torneios de tênis de mesa: inscrições, grupos, mata-mata, horários por mesa, modo telão, súmulas, contas de organizador e créditos.

É um site estático (HTML + JavaScript, sem etapa de build). Os dados ficam no **Supabase** (banco + login por e-mail) e o site é publicado na **Vercel**.

## Como colocar no ar

### 1. Supabase (banco de dados e login)
1. Crie uma conta grátis em https://supabase.com e clique em **New project**. Região sugerida: São Paulo.
2. Vá em **SQL Editor > New query**, cole o conteúdo de `supabase/schema.sql` e clique em **Run**.
3. Para trazer os torneios do site antigo, faça o mesmo com `supabase/seed.sql`.
4. Em **Project Settings > API**, copie a **Project URL** e a chave **publishable** (ou anon public) e coloque as duas em `config.js`.
5. Em **Authentication > URL Configuration**, coloque o endereço do site (por exemplo `https://torneios.vercel.app`) em **Site URL** e em **Redirect URLs**.

### 2. Vercel (publicação)
1. Crie uma conta grátis em https://vercel.com entrando com o GitHub.
2. Clique em **Add New > Project**, escolha este repositório e clique em **Deploy**. Não precisa configurar nada: é um site estático.
3. Cada vez que algo for enviado para o GitHub, a Vercel publica a nova versão sozinha.

### 3. Virar dono do site
1. Abra o site, clique em **Entrar** e entre com o seu e-mail.
2. No Supabase, em **SQL Editor**, rode (trocando pelo seu e-mail):
   ```sql
   insert into public.site_admins select id from auth.users where email = 'SEU_EMAIL';
   ```
3. Recarregue o site. Agora você vê o **Painel do dono** na Área do organizador.

## Como funciona a segurança
- Qualquer pessoa vê os torneios, grupos, chaves e horários, sem login.
- Para se inscrever, o jogador entra com o e-mail (link mágico, sem senha).
- O organizador só altera os torneios que ele criou. Criar torneio exige conta de organizador e crédito (1 grátis + créditos liberados pelo dono) ou assinatura ativa.
- Créditos, planos e preços só o dono do site altera.
- Essas regras ficam no banco (`supabase/schema.sql`, função `docs_guard`), não só nas telas.

## Arquivos
- `index.html`: o site inteiro (telas e regras de torneio).
- `app.js`: liga o site ao Supabase (dados em tempo real, login, downloads).
- `config.js`: endereço e chave pública do seu projeto Supabase.
- `supabase/schema.sql`: tabelas, regras de segurança e tempo real.
- `supabase/seed.sql`: torneios copiados do site antigo.

## Contas sem e-mail (modo manual)
- Jogadores se inscrevem sem conta. Para isso, ligue Authentication → Sign In / Providers → "Allow anonymous sign-ins".
- Organizadores entram com e-mail e senha. Crie cada um em Authentication → Users → Add user → Create new user, marcando "Auto Confirm User". Nenhum e-mail é enviado.
- Para definir a senha de uma conta que já existe, rode no SQL Editor:
  `update auth.users set encrypted_password = extensions.crypt('SENHA', extensions.gen_salt('bf')) where email = 'EMAIL';`

---
impacto: nada_mudou
secao: corrigido
titulo: Imagens anexadas voltam a sair quando o Supabase usa uma URL interna
---

O WAHA recebia a URL pública da imagem assinada e, em instalações locais,
tentava baixar o arquivo de `localhost` dentro do próprio contêiner. O envio
falhava mesmo com a imagem já salva no Storage. Agora o WAHA recebe o endereço
interno do Supabase apenas para baixar arquivos assinados; a URL do navegador
continua pública. Nenhuma configuração nova é necessária.

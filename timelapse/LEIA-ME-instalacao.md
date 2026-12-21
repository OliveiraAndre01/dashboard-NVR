# Time-lapse: instalação no servidor de produção (Windows)

Este pacote tem tudo o que foi montado no teste, já com as correções:

- **Captura** (serviço `TimelapseCapture`): 1 foto a cada 20 min (3 por hora, 30 por dia), JPEG q1, canal 201 (lente fixa), das 08:00 às 18:00, todos os dias (segunda a domingo). A conexão com a câmera fica aberta o horário todo, porque também alimenta o ao vivo.
- **Página web** (serviço `TimelapseWeb`, porta 8080): ao vivo, fotos por dia, vídeos e geração de time-lapse.
- **Vídeo do dia** (tarefa `TimelapseDaily`): todo dia às 18:15.
- **Limpeza automática** (tarefa `TimelapseCleanup`, nova): todo dia às 19:00 apaga as fotos com mais de 90 dias e, se as fotos passarem de 300 GB, apaga os dias mais antigos. Vídeos não são apagados.
- **Vídeo ao vivo na página** (novo): a aba Ao vivo mostra o vídeo da câmera com alguns segundos de atraso. Por padrão (`$LiveSource = 'captura'`) ele reaproveita a conexão que a captura já tem com a câmera, então não abre nenhum fluxo a mais e funciona no horário de captura. Fora do horário, a página mostra a última foto. O botão "Última foto" continua disponível.
- **Janela "Gerar Time-lapse"** no próprio servidor, com atalho na Área de Trabalho de todos os usuários.
- **Instalador único** `install-all.ps1`: pede a senha da câmera, testa a câmera e instala tudo. Pode ser rodado de novo sem problema.

## Antes de começar

No servidor, em um PowerShell:

```powershell
Test-NetConnection 10.65.40.251 -Port 554
Get-PSDrive -PSProvider FileSystem
```

1. `TcpTestSucceeded : True` confirma que o servidor alcança a câmera sem VPN.
2. Escolha o disco com **pelo menos 320 GB livres** (300 GB de fotos + vídeos + folga). Se não for o C:, use por exemplo `D:\Timelapse` e troque o `$BaseDir` no passo 2.
3. Veja se a porta 8080 está livre (o HikCentral usa várias portas): `Get-NetTCPConnection -LocalPort 8080 -State Listen`. Se aparecer algo, use outra porta, por exemplo 8090, no passo 2. O instalador também confere isso.

## 1. Copiar os arquivos

A estrutura final fica assim (troque `C:` se usar outro disco):

```
C:\Timelapse\ffmpeg\bin\ffmpeg.exe e ffprobe.exe
C:\Timelapse\nssm\nssm.exe
C:\Timelapse\scripts\        <- conteúdo deste pacote
```

**FFmpeg e NSSM:** o mais simples é copiar as pastas `C:\Timelapse\ffmpeg` e `C:\Timelapse\nssm` inteiras do PC de teste para o servidor. Se preferir baixar de novo: FFmpeg da BtbN (`ffmpeg-master-latest-win64-gpl.zip`, em github.com/BtbN/FFmpeg-Builds/releases) e NSSM 2.24 64 bits (github.com/fawno/nssm.cc/releases, use o `win64\nssm.exe`).

**Scripts:** extraia o `timelapse-producao.zip` em `C:\Timelapse\` (ele já cria a pasta `scripts`). Se não der para baixar o zip no servidor, cole o bloco de instalação que mandei na conversa: ele grava os mesmos arquivos.

## 2. Conferir o config.ps1

O zip traz `config.exemplo.ps1`, para nunca sobrescrever um `config.ps1` que já tem a senha. **Em instalação nova**, renomeie `config.exemplo.ps1` para `config.ps1`. **Em atualização**, mantenha o seu `config.ps1`.

Abra `C:\Timelapse\scripts\config.ps1` no Bloco de Notas e confira:

| Item | Valor |
|---|---|
| `$RtspUrl` | `rtsp://admin:SENHA@10.65.40.251:554/Streaming/Channels/201` (deixe `SENHA`: o instalador pergunta) |
| `$BaseDir` | `C:\Timelapse` (ou o disco escolhido, sem espaços) |
| `$WebPort` | `8080` (ou a porta livre) |
| `$RetentionDays` / `$StorageBudgetGB` | `90` / `300` |

O instalador troca `SENHA` pela senha que você digitar, já codificando o `@` como `%40`. Se você copiou o `config.ps1` do PC de teste, ele já tem a senha e o instalador não pergunta.

## 3. Instalar

PowerShell **como Administrador**:

```powershell
Get-ChildItem C:\Timelapse\scripts -Recurse | Unblock-File
powershell -ExecutionPolicy Bypass -File C:\Timelapse\scripts\install-all.ps1
```

O script mostra cada etapa e termina com o estado dos serviços e os endereços da página, por exemplo `http://10.65.40.20:8080/`.

## 4. Conferir

Durante o horário de captura, depois de 1 ou 2 minutos:

```powershell
Get-Content C:\Timelapse\logs\capture.log -Tail 10
(Get-ChildItem "C:\Timelapse\frames\$(Get-Date -Format yyyy-MM-dd)" -Filter *.jpg).Count
```

Com 1 foto a cada 20 min, a primeira foto pode levar até 20 min para aparecer; o log já mostra `Iniciando FFmpeg` na hora. Abra a página de outro computador da rede e veja a aba **Ao vivo**.

Fora do horário, o log mostra `Fora da janela de captura. Aguardando até ...`, e isso é normal.

## 5. Desligar o PC de teste

Com o servidor capturando, no PC de teste (PowerShell como Administrador):

```powershell
cd C:\Timelapse\scripts
& C:\Timelapse\nssm\nssm.exe stop TimelapseCapture
& C:\Timelapse\nssm\nssm.exe remove TimelapseCapture confirm
& C:\Timelapse\nssm\nssm.exe stop TimelapseWeb
& C:\Timelapse\nssm\nssm.exe remove TimelapseWeb confirm
Unregister-ScheduledTask -TaskName TimelapseDaily -Confirm:$false
```

**Fotos do teste:** se quiser mantê-las, copie as pastas de `C:\Timelapse\frames\` do PC de teste para a mesma pasta no servidor. Elas aparecem na página e entram nos vídeos.

## Uso no dia a dia

| Para | Faça |
|---|---|
| Ver o que aconteceu | `logs\capture.log` (captura), `logs\web.log` (página), `logs\timelapse.log` (vídeos), `logs\cleanup.log` (limpeza), `logs\live.log` (ao vivo) |
| Ver o uso de disco | `powershell -File C:\Timelapse\scripts\measure.ps1` |
| Simular a limpeza sem apagar | `powershell -File C:\Timelapse\scripts\cleanup.ps1 -WhatIf` |
| Mudar intervalo, horário ou senha | Edite o `config.ps1` e rode `Restart-Service TimelapseCapture, TimelapseWeb` |
| Mudar porta ou horários das tarefas | Edite o `config.ps1` e rode o `install-all.ps1` de novo |
| Gerar um vídeo | Pela página (aba Gerar time-lapse), pela janela "Gerar Time-lapse" ou `make-timelapse.ps1 -From 2026-12-01 -To 2026-12-05` |
| Remover tudo | `uninstall-all.ps1` (fotos e vídeos ficam) |

## Cuidados no servidor HikCentral / pStor

- **Processador:** gerar vídeo usa bastante CPU por alguns minutos (3 meses com todas as fotos pode passar de 1 hora). Só um vídeo é gerado por vez. Para períodos longos, use "1 a cada 6" ou "1 a cada 15".
- **Antivírus:** se o servidor tiver antivírus corporativo, peça exclusão para `C:\Timelapse\frames` (são ~30 arquivos novos por dia).
- **Segurança:** a página não tem senha. Qualquer pessoa da rede que souber o endereço vê as imagens e pode gerar vídeos, mas não consegue apagar nada. Se precisar, dá para restringir a regra de firewall `Timelapse Web` a alguns IPs ou colocar login.
- **Conta do serviço:** os serviços rodam como SYSTEM. Se a captura der erro `-138` com a câmera acessível, rode o serviço com uma conta do domínio: `nssm set TimelapseCapture ObjectName DOMINIO\usuario senha` e `nssm restart TimelapseCapture`.

## Problemas comuns

- **`453 Not Enough Bandwidth`:** a câmera atingiu o limite de fluxos simultâneos (HikCentral, captura, ao vivo, outros clientes). Com `$LiveSource = 'captura'` (padrão) o ao vivo não abre conexão nova. Só o modo `'rtsp'` (serviço `TimelapseLive`, canal `$LiveChannel` ou `$LiveRtspUrl`) precisa de folga na câmera.
- **Ao vivo mostra "O navegador não reproduz o formato de vídeo da câmera":** o vídeo da câmera está em H.265. O padrão já é `$LiveTranscode = $true`, que converte para H.264 720p a 15 fps (gasta um pouco de CPU). Confira se o `config.ps1` não tem `$LiveTranscode = $false`.
- **Ao vivo não conecta:** veja `logs\live.log` e `logs\ffmpeg-live.log`.

- **`-138` no capture.log:** o servidor não alcança a câmera. Rode o `Test-NetConnection` do início.
- **`401 Unauthorized`:** senha errada. Troque `$RtspUrl` no `config.ps1` (o `@` da senha vira `%40`) e reinicie o serviço.
- **A página não abre de outro computador:** teste `http://localhost:8080/` no próprio servidor. Se abrir lá, é firewall de rede ou VLAN.
- **"A porta 8080 já está em uso":** troque `$WebPort` no `config.ps1` e rode o `install-all.ps1` de novo.

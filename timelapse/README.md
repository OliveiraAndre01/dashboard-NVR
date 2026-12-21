# Resumo do sistema – Time-lapse e transmissão ao vivo

**Servidor:** 10.65.40.202 (Windows, 24 núcleos) · **Pasta:** `C:\Timelapse` · **Situação em 21/12/2026:** em produção

## Componentes
Todos são serviços do Windows (NSSM), com início automático e reinício sozinho em caso de falha.

| Serviço | Câmera | O que faz |
|---|---|---|
| TimelapseCapture | 10.65.40.251 (Hikvision DS-2CD3666G2T, 6 MP) | 1 foto JPEG a cada 20 min, 08:00–18:00, todos os dias, em `frames\`. Da mesma conexão gera o ao vivo 720p da página web. |
| TimelapseWeb | 10.65.40.251 (imagens vindas da captura) | Página web: time-lapse, vídeos gerados e ao vivo da .251. |
| TimelapseYouTube | 10.65.40.252 (Hikvision DS-2DE4215IW-DE, canal 101) | Converte para H.264 1080p30 e envia ao YouTube Live (não listado) 24 h por dia. |

Tarefas agendadas: **TimelapseDaily** (vídeo do dia, 18:15) e **TimelapseCleanup** (19:00; apaga fotos com mais de 90 dias ou acima de 300 GB).

## Portas
| Porta | Sentido | Destino | Uso |
|---|---|---|---|
| TCP 554 | saída | 10.65.40.251 e 10.65.40.252 | RTSP, 1 conexão por câmera |
| TCP 8080 | entrada | servidor | Página web (regra de firewall "Timelapse Web") |
| TCP 443 | saída | a.rtmps.youtube.com | Envio ao YouTube (RTMPS criptografado) |

A porta 1935 (RTMP sem criptografia) não é usada; está bloqueada na rede.

## Recursos medidos (21/12/2026, 11:26)
- **CPU:** cerca de 8% do servidor (os dois FFmpeg: 4,9% + 3,2%)
- **RAM:** cerca de 550 MB (209 MB + 336 MB)
- **Upload de internet:** cerca de 4 Mbit/s contínuos (uns 43 GB/dia), só para o YouTube
- **Disco:** cerca de 50 MB/dia de fotos (≈ 4,5 GB em 90 dias; limite de 300 GB). Vídeos gerados não são apagados automaticamente.

## Onde olhar
- Configuração: `C:\Timelapse\scripts\config.ps1` (inclui a chave do YouTube; não compartilhar)
- Logs: `C:\Timelapse\logs\` (`capture.log`, `youtube.log`, `cleanup.log`)

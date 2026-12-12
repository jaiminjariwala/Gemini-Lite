# <img src="Sources/GeminiLite/Resources/ProviderIcons/google.png" width="30" height="30" align="absmiddle" alt=""> Gemini Lite

**Gemini Lite uses generative UI to match the interface to the question.**

**Problem**<br>
When I ask Codex or Gemini a question, I often get a written explanation first. Sometimes I just want to see when the rain clears, spot a trend across countries or trace how two services connect.

**Action**<br>
I built the frontend infrastructure for this macOS app end to end. The app routes each question, validates model responses and fetches data as needed. It then chooses what to show in chat, from a short text reply to an interactive view built with SwiftUI or Excalidraw.

**Solution**<br>
Scroll through a live forecast to find a dry hour for a walk. Switch a chart from GDP to population to compare the same countries. Select part of a system diagram and ask Gemini to revise it. Each interaction builds on the original question.

**Future Goals**<br>
I want to add interactive maps, timelines and simulations, then connect them so a change in one view updates the others. Pick a hiking route and see the forecast along the trail at each hour. Move a departure time and see which stretches you’d walk in the rain. In a system diagram, change the number of workers and watch how a simulated queue responds.

**My standards for interface design and user experience**<br>
I hold generated interfaces to the same high standards as screens I design by hand. Labels should stay legible, controls should respond immediately, and motion should help people follow what changed.

I also want people to know when they can trust an answer. Charts should cite their sources, simulations should explain their assumptions, and missing or outdated data should be easy to spot. When a sentence is clearer, use a sentence.

[Download Gemini Lite v0.1.0 and read the installation guide](https://github.com/jaiminjariwala/Gemini-Lite/releases/tag/v0.1.0) · Apple silicon · macOS 14 or later

## See it in action

Click a preview to watch the full recording.

### Architecture

Select part of a diagram and ask Gemini to revise it.

[![Editable architecture diagrams](docs/architecture-preview.svg)](https://res.cloudinary.com/deodbdaxc/video/upload/gemini-lite-architecture_clbp6y.mp4)

### Charts & metrics

Switch metrics and chart types to compare countries over time.

[![Interactive charts and metrics](docs/interactive-charts-preview.svg)](https://res.cloudinary.com/deodbdaxc/video/upload/gemini-lite-interactive-charts_u6tooj.mp4)

### Live weather

Scroll through the hours, switch units and expand the week.

[![Live weather forecasts](docs/weather-preview.svg)](https://res.cloudinary.com/deodbdaxc/video/upload/gemini-lite-weather_q8o3fl.mp4)

## Why I’m building Gemini Lite

[Eraser](https://www.eraser.io/) inspired me to start with the diagram. I wanted that same freedom to explore an idea in other contexts, too. When I compare countries, I want to switch from GDP to population on the same chart. When I’m planning a walk, I want to slide through the forecast and see when the rain clears. A little color, a clean layout and a weather frog make that exploration more fun. <img src="docs/weather-frog.svg" width="22" height="22" align="absmiddle" alt="Gemini Lite weather frog">

I also wanted room to experiment without another subscription. [Eraser’s free plan](https://www.eraser.io/pricing) includes 3 files and 3 AI credits. Gemini Lite is free to use with your own API key. [Google’s Gemini API limits and charges](https://ai.google.dev/gemini-api/docs/pricing) still apply.

## How it works

The Swift app decides where each question goes. For example, “Weather in Tokyo” can go straight to Open-Meteo. “Design a ride-sharing app” goes to Gemini, which returns a graph the app can validate and open in Excalidraw. A plain text answer stays in chat.

On macOS 26 or later, click the microphone to dictate a prompt on your Mac. You can edit the text before sending it.

### System architecture

This architecture shows what I built and what each component looks like.

[![Gemini Lite workflow from prompt to data sources, interactive views and canvas edits](docs/workflow.svg)](docs/workflow.svg)

### Request flow

This shows how information travels through the application.

```mermaid
flowchart LR
    V[On-device dictation] --> A[SwiftUI composer]
    A --> B[WorkspaceStore]
    K[Keychain] -.-> B
    B --> C[Local parser]
    B --> D[Gemini API]
    C --> W[WeatherClient]
    C --> S[StatisticsClient]
    D --> W
    D --> S
    W --> O[Open-Meteo]
    O --> F[Forecast]
    S --> I[World Bank]
    S --> G[Gemini Search]
    I --> M[Chart]
    G --> M
    D --> T[Chat reply]
    D --> P[Diagram preview]
    P --> E[Excalidraw]
    E -. Area edit .-> B
    F --> L[Saved workspace]
    M --> L
    E --> L
    T --> L
```

[Request routing](Sources/GeminiLiteCore/LocalDataRequest.swift) · [Gemini client](Sources/GeminiLiteCore/CloudClient.swift) · [Chart data](Sources/GeminiLiteCore/StatisticsClient.swift) · [Weather data](Sources/GeminiLiteCore/Weather.swift)

## Credits & inspiration

- [Google Gemini](https://gemini.google.com/) inspired the project and powers the conversation.
- [Eraser](https://www.eraser.io/) inspired the architecture diagrams. [Excalidraw](https://excalidraw.com/) powers the editable canvas.
- [Oddfellows’ Weather Froggy](https://oddfellows.tv/work/weatherfroggy) inspired the illustrated weather scenes.
- [OpenAI’s GPT-6 and Intelligent UI](https://openai.com/index/gpt-6-for-everyone/) inspired the interactive charts.

Forecasts come from [Open-Meteo](https://open-meteo.com/). Country comparisons use [World Bank Open Data](https://data.worldbank.org/) for supported indicators.

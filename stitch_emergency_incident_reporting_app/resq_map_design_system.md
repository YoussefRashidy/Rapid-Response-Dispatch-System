---
name: "ResQ Map"
description: "Clean, modern emergency-services design system with a dark navy and white base, high-clarity semantic severity coding (1-5), and map-first spatial hierarchy."
---

## Overview

ResQ Map is a citizen-facing emergency response and reporting interface designed for high-stress, daylight-readable mobile use. It pairs a high-contrast dark navy (`#0F172A`) and crisp white (`#FFFFFF`) foundation with unambiguous semantic status colors, generous tap targets, and rounded cards anchored over an interactive OpenStreetMap-style map.

The visual style is **Modern Utility**: calm, structured, and immediately scannable, avoiding decorative clutter so citizens can report incidents and track response status in seconds.

## Colors

The palette anchors on **Dark Navy** (`#0F172A`) and **White** (`#FFFFFF`) for maximum legibility, reserving saturated hues strictly for emergency severity and dispatch status:

- **Primary (`#0F172A`) & Surface (`#FFFFFF`):** Crisp, high-contrast foundation for navigation, headers, and bottom-sheet forms.
- **Emergency Red (`#EF4444`):** Critical emergencies, severity level 5, and primary emergency submission actions.
- **Amber (`#F59E0B`):** Medium severity (level 3) and caution states.
- **Green (`#22C55E`):** Available/resolved status and low severity (level 1).
- **Blue (`#3B82F6`):** Assigned/active dispatch and current GPS location indicators.
- **Severity Scale (1–5):** Color-coded progression from Green (`#22C55E`) at level 1, Lime (`#84CC16`) at level 2, Amber (`#F59E0B`) at level 3, Orange (`#F97316`) at level 4, to Red (`#EF4444`) at level 5.

Always pair color with a clear numeric level, icon, or status label so meaning never relies on color alone.

```yaml
colors:
  primary: "#0F172A"
  on-primary: "#FFFFFF"
  primary-container: "#283044"
  on-primary-container: "#FFFFFF"
  surface: "#FFFFFF"
  on-surface: "#0F172A"
  surface-container-low: "#F8FAFC"
  surface-container: "#F1F0F8"
  surface-container-high: "#E2E2E9"
  on-surface-variant: "#45464D"
  outline: "#76777D"
  outline-variant: "#E2E2E9"
  emergency-red: "#EF4444"
  emergency-action: "#DC2626"
  on-emergency-action: "#FFFFFF"
  emergency-container: "#FFEDEB"
  on-emergency-container: "#68000A"
  amber: "#F59E0B"
  amber-container: "#FFEEDE"
  on-amber-container: "#472A00"
  green: "#22C55E"
  green-container: "#C5FFC9"
  on-green-container: "#003915"
  blue: "#3B82F6"
  blue-container: "#EDF0FF"
  on-blue-container: "#002E6A"
  severity-1: "#22C55E"
  severity-1-container: "#DCFCE7"
  on-severity-1: "#003915"
  severity-2: "#84CC16"
  severity-2-container: "#ECFCCB"
  on-severity-2: "#1A2E05"
  severity-3: "#F59E0B"
  severity-3-container: "#FEF3C7"
  on-severity-3: "#472A00"
  severity-4: "#F97316"
  severity-4-container: "#FFEDD5"
  on-severity-4: "#431407"
  severity-5: "#EF4444"
  severity-5-container: "#FEE2E2"
  on-severity-5: "#420006"
```

## Typography

**Red Hat Text** provides geometric clarity for headings and key action labels, paired with **Instrument Sans** for highly legible form copy and metadata, and **Spline Sans Mono** for GPS coordinates and incident IDs.

```yaml
typography:
  headline-lg:
    fontFamily: "Red Hat Text"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 34px
    letterSpacing: -0.3px
  headline-md:
    fontFamily: "Red Hat Text"
    fontSize: 22px
    fontWeight: 700
    lineHeight: 28px
    letterSpacing: -0.2px
  title-lg:
    fontFamily: "Red Hat Text"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.1px
  title-md:
    fontFamily: "Red Hat Text"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Instrument Sans"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Instrument Sans"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Red Hat Text"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.1px
  label-md:
    fontFamily: "Instrument Sans"
    fontSize: 13px
    fontWeight: 600
    lineHeight: 18px
    letterSpacing: 0.1px
  label-sm:
    fontFamily: "Instrument Sans"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0.1px
  mono-sm:
    fontFamily: "Spline Sans Mono"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0px
```

## Layout & Spacing

A **Fluid Grid** optimized for mobile viewports (`390px`), anchored by a full-bleed map canvas on top and an elevated rounded bottom sheet below. A strict `4px` / `8px` spacing scale ensures large, comfortable tap targets (minimum `48px` height for primary controls and severity buttons).

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 24px
  section: 32px
  page-margin: 16px
```

## Elevation & Depth

Hierarchy is communicated through crisp **surface separation** and **soft ambient shadows** on floating map controls and the bottom sheet. Map overlays and sheets use subtle `outline-variant` borders (`1px`) paired with clean white surfaces so they read clearly over street map tiles.

## Shapes

Generously rounded corners create a calm, approachable, and modern feel while clearly delineating interactive tap targets.

```yaml
rounded:
  sm: 8px
  DEFAULT: 12px
  md: 16px
  lg: 20px
  xl: 28px
  full: 9999px
```

## Motion & Micro-interaction

Interactions are immediate and decisive. Button presses, severity selection, and pin adjustments respond within `120ms` using `ease-out` transitions. Bottom-sheet expansions decelerate smoothly over `240ms`. Nothing loops purely for decoration; only the active GPS location ring uses a subtle, low-contrast pulse.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 160ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

- **Tone of voice:** Calm, direct, and reassuring. Avoid alarmist jargon or unnecessary punctuation.
- **Capitalisation:** Sentence case for headings, labels, and descriptions; concise title case for primary navigation items ("Report", "My Reports").
- **Button labels:** Clear action verbs naming the exact outcome (e.g., "Report Emergency", "Update Pin").
- **Location & status copy:** Explicit, factual indicators (e.g., "Using current location", "Tap or drag pin to adjust").

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Input Field** → `@components/input-field.html` — `input-field-text`, `input-field-icon`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`

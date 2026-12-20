#!/usr/bin/env python3
"""Remove telemetry and analytics from an extracted Ascendara app.asar."""

import pathlib
import sys


def replace_exact(path: pathlib.Path, old: str, new: str, count: int = 1) -> None:
    text = path.read_text(encoding="utf-8")
    found = text.count(old)
    if found != count:
        raise SystemExit(f"{path}: expected {count} match(es), found {found}: {old[:80]!r}")
    path.write_text(text.replace(old, new), encoding="utf-8")


def main() -> None:
    app = pathlib.Path(sys.argv[1])

    analytics = app / "electron/modules/app/analytics.js"
    analytics.write_text(
        'function sendAnalyticsEvent() {}\n'
        'function linkProvider() { return "unknown"; }\n'
        'function trackDownloadOutcome() {}\n'
        "module.exports = { sendAnalyticsEvent, linkProvider, trackDownloadOutcome };\n",
        encoding="utf-8",
    )

    live_ping = app / "electron/modules/app/livePing.js"
    live_ping.write_text(
        "function startLivePing() {}\n"
        "function stopLivePing() {}\n"
        "function refreshLivePing() {}\n"
        "module.exports = { startLivePing, stopLivePing, refreshLivePing };\n",
        encoding="utf-8",
    )

    replace_exact(
        app / "electron/modules/library/installSize.js",
        "async function report(gameInfoPath) {",
        "async function report(gameInfoPath) {\n  return;",
    )

    replace_exact(
        app / "electron/modules/library/launchExecutable.js",
        "async function reportLaunchOutcome({\n"
        "  gameInfoPath,\n"
        "  gameDirectory,\n"
        "  executable,\n"
        "  durationMs,\n"
        "  quickExit,\n"
        "}) {",
        "async function reportLaunchOutcome({\n"
        "  gameInfoPath,\n"
        "  gameDirectory,\n"
        "  executable,\n"
        "  durationMs,\n"
        "  quickExit,\n"
        "}) {\n"
        "  return;",
    )

    for assets in (app / "electron/assets", app / "build/assets"):
        if not assets.is_dir():
            continue

        index = assets / "index-CJ_vwlFF.js"
        replace_exact(
            index,
            '$v?xWe().then(t=>{if(!t){z0=!0,Jw.length=0;return}$w=BWe($v,{config:{send_page_view:!1}}),jj($w,{app_version:"12.4.2",platform:window.electron?.getPlatform?.()||"unknown"});for(const e of Jw.splice(0))e($w)}).catch(t=>{z0=!0,Jw.length=0,console.warn("[Analytics] Unavailable:",t)}):z0=!0;',
            "z0=!0;",
        )
        replace_exact(
            index,
            "function Mp(t,e={}){Uj(a=>Gj(a,t,PWe(e)))}",
            "function Mp(t,e={}){}",
        )
        replace_exact(
            index,
            'function NWe(t){const e=t.split("/").filter(Boolean)[0]||"home";Uj(a=>Gj(a,"page_view",{page_title:e,page_path:`/${e}`,page_location:`${window.location.origin}/${e}`}))}',
            "function NWe(t){}",
        )
        replace_exact(
            index,
            'function RWe(t){Uj(e=>{TWe(e,t?.uid||null),jj(e,{signed_in:t?"true":"false"})})}',
            "function RWe(t){}",
        )
        replace_exact(
            index,
            'function LWe(){const t=window.electron;if(!t)return()=>{};const e=[t.onAnalyticsEvent?.(a=>{a?.name&&Mp(a.name,a.params||{})}),t.onGameLaunchSuccess?.((a,n)=>Mp("game_launch",{game:n?.game})),t.onGameLaunchError?.((a,n)=>Mp("game_launch_failed",{game:n?.game,reason:n?.error}))];return()=>e.forEach(a=>a?.())}',
            "function LWe(){return()=>{}}",
        )

        download = assets / "Download-CRxXxtOL.js"
        replace_exact(
            download,
            'try{await fetch(`${At}/stats/download`,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({game:w.game})})}catch(ne){console.error("Failed to track download:",ne)}',
            "",
            count=2,
        )

        welcome = assets / "Welcome-2ta2L2W2.js"
        replace_exact(
            welcome,
            'try{const a=await window.electron.getAuthHeaders(),l=await fetch(`${ct}/auth/token`,{headers:a});if(l.ok){const{token:x}=await l.json(),c={source:t};ns&&(c.link=ns),await fetch(`${ct}/app/downloadedfrom`,{method:"POST",headers:{"Content-Type":"application/json",Authorization:`Bearer ${x}`},body:JSON.stringify(c)})}}catch(a){console.error("Failed to send referral source:",a)}',
            "",
        )


if __name__ == "__main__":
    main()

"""Prove del verbale con dati finti: python prove.py (serve python-docx, solo su Windows)."""
import copy
import glob
import http.server
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time

import docx

QUI = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(QUI, "verbale-postazione.ps1")

BUONO = {
    "data": "2026-01-10 09:00", "eseguitoComeAmministratore": True, "utenteCheEsegue": "prova",
    "pc": {"nome": "PC-PROVA", "produttore": "Acme", "modello": "M1", "seriale": "SN1",
           "sistema": "Windows 11 Pro", "release": "25H2", "build": 26200, "ultimoAvvio": "2026-01-09 08:00"},
    "wsc": {"firewall": 0, "antivirus": 0},
    "antivirus": ["Windows Defender"],
    "difensore": {"attivo": True, "tempoReale": True, "manomissioni": True, "modalita": "Normal",
                  "versione": "1.2.3.4", "aggiornate": "2026-01-09 07:00"},
    "firewall": [{"nome": "Domain", "attivo": True, "ingresso": "Block"}, {"nome": "Public", "attivo": True, "ingresso": "Block"}],
    "aggiornamenti": {"ultimi": [{"id": "KB1111111", "data": "2026-01-05"}], "ultimaRicerca": "2026-01-09 08:00",
                      "mancanti": [], "definizioni": 0},
    "disco": {"unita": "C:", "valoreShell": 1,
              "volumi": [{"unita": "C:", "stato": "FullyEncrypted", "protezione": "On", "percentuale": 100,
                          "metodo": "XtsAes256", "protettori": ["Tpm", "RecoveryPassword"]}]},
    "tpm": {"presente": True, "pronto": True, "versione": "2.0"},
    "account": {"amministratori": ["PC-PROVA\\prova"], "utentiAttivi": ["prova"],
                "adminPredefinito": False, "ospite": False},
    "blocco": {"screensaverAttivo": True, "conPassword": True, "secondi": 600,
               "salvaschermo": True, "criterioSecondi": 0,
               "schermoSpento": {"rete": 0, "batteria": 0}, "passwordRisveglio": {"rete": 1, "batteria": 1}},
    "secureBoot": 1,
    "programmi": [{"nome": "Programma A", "versione": "1.0", "editore": "Acme"}],
}


def cattivo():
    d = copy.deepcopy(BUONO)
    d["data"] = "2026-01-11 09:00"
    d["pc"].update(sistema="Windows 10 Pro", release="22H2", build=19045)
    d["wsc"] = {"firewall": 2, "antivirus": 2}
    d["firewall"][1]["attivo"] = False
    d["aggiornamenti"]["mancanti"] = ["Aggiornamento <di> prova & \"virgolette\"\u0001"]
    d["disco"]["volumi"] = [{"unita": "C:", "stato": "FullyDecrypted", "protezione": "Off", "percentuale": 0,
                             "metodo": "None", "protettori": []}]
    d["account"].update(adminPredefinito=True, ospite=True)
    d["blocco"].update(screensaverAttivo=False)
    d["secureBoot"] = 0
    d["programmi"] = [{"nome": "Programma A", "versione": "2.0", "editore": "Acme"}]
    return d


def illeggibile():
    d = copy.deepcopy(BUONO)
    d["pc"]["nome"] = "PC-VUOTO"
    d["eseguitoComeAmministratore"] = False
    d["wsc"] = {"firewall": None, "antivirus": None}
    d["antivirus"] = None
    d["firewall"] = None
    d["aggiornamenti"] = {"ultimi": [], "ultimaRicerca": "", "mancanti": None, "definizioni": None}
    d["difensore"] = None
    d["tpm"] = None
    d["disco"] = {"unita": "C:", "volumi": None, "valoreShell": 1}
    d["account"] = {"amministratori": None, "utentiAttivi": None, "adminPredefinito": None, "ospite": None}
    d["blocco"] = {"screensaverAttivo": False, "conPassword": False, "secondi": 0,
                   "salvaschermo": False, "criterioSecondi": 0, "schermoSpento": None, "passwordRisveglio": None}
    d["secureBoot"] = None
    d["programmi"] = None
    return d


def esegui(dati, uscita):
    f = os.path.join(uscita, "dati-di-prova.txt")
    with open(f, "w", encoding="utf-8") as h:
        json.dump(dati, h)
    prima = set(glob.glob(os.path.join(uscita, "*.docx")))
    r = subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", SCRIPT,
                        "-DaDati", f, "-Uscita", uscita], capture_output=True)
    assert r.returncode == 0, r.stderr.decode("cp850", "replace")
    nuovi = sorted(set(glob.glob(os.path.join(uscita, "*.docx"))) - prima)
    assert len(nuovi) == 1, (r.stdout.decode("cp850", "replace"), r.stderr.decode("cp850", "replace"))
    with open(nuovi[0][:-5] + ".json", encoding="utf-8-sig") as h:
        esiti = {e["controllo"]: e["esito"] for e in json.load(h)["esiti"]}
    assert set(esiti.values()) <= {"Regolare", "Da correggere", "Da verificare", "Informazione"}, esiti
    d = docx.Document(nuovi[0])
    testo = "\n".join([p.text for p in d.paragraphs] + [c.text for t in d.tables for r_ in t.rows for c in r_.cells])
    return esiti, testo


def variante(**cambi):
    d = copy.deepcopy(BUONO)
    d["pc"]["nome"] = "PC-VARIANTE"
    for chiave, valore in cambi.items():
        if isinstance(valore, dict):
            d[chiave].update(valore)
        else:
            d[chiave] = valore
    return d



DOMINIO_BUONO = {
    "data": "2026-01-10 09:00",
    "dominio": {
        "nome": "esempio.it", "risolto": True,
        "spf": ["v=spf1 include:posta.esempio.net -all"], "dmarc": ["v=DMARC1; p=reject"], "mx": ["mx.esempio.it"],
        "certificato": {"host": "esempio.it", "scadenza": "2026-06-30", "emittente": "CA di prova", "errori": "None"},
        "passaggioHttps": "si",
        "sito": {"indirizzo": "https://esempio.it/", "stato": 200, "presenti": {"HSTS": True, "CSP": True}},
        "visita": {"finale": "esempio.it", "caricamentoCompleto": True, "cookie": [], "terzi": []},
    },
}


def dominio(**cambi):
    d = copy.deepcopy(DOMINIO_BUONO)
    d["dominio"].update(cambi)
    return d


def prove_dominio(controlla, u):
    e, t = esegui(DOMINIO_BUONO, u)
    for c in ["SPF", "DMARC", "Certificato del sito", "Passaggio a HTTPS", "Intestazioni di sicurezza"]:
        controlla(f"dominio in ordine: {c} Regolare", e[c] == "Regolare")
    controlla("dominio in ordine: niente sezione PC", "Appendice" not in t and "Firewall" not in e)
    for frase in ["Chiusura -all: i mittenti non elencati vengono rifiutati", "Criterio reject applicato al 100% dei messaggi",
                  "HSTS: presente", "CSP: presente", "Pagina letta: https://esempio.it/, codice 200", "Mancano 1"]:
        controlla(f"dettaglio dominio: {frase}", frase in t)

    male = dominio(
        spf=[], dmarc=[], passaggioHttps="no",
        certificato={"host": "esempio.it", "scadenza": "2026-06-30", "emittente": "CA", "errori": "RemoteCertificateNameMismatch"},
        sito={"indirizzo": "https://esempio.it/", "stato": 200, "presenti": {"HSTS": False, "CSP": True}},
        visita={"finale": "esempio.it", "caricamentoCompleto": True,
                "cookie": [{"nome": "traccia", "dominio": "terzo.example", "scadenza": "400 giorni", "terzi": True}],
                "terzi": ["terzo.example"]})
    male["data"] = "2026-01-11 09:00"
    e, t = esegui(male, u)
    for c in ["SPF", "DMARC", "Certificato del sito", "Passaggio a HTTPS"]:
        controlla(f"dominio messo male: {c} Da correggere", e[c] == "Da correggere")
    for c in ["Intestazioni di sicurezza", "Cookie al primo caricamento", "Domini di terzi contattati"]:
        controlla(f"dominio messo male: {c} Da verificare", e[c] == "Da verificare")
    controlla("cookie elencato nel Word", "traccia" in t and "400 giorni" in t)
    controlla("dettaglio cookie e terzi nel Word", "traccia (terzo.example, 400 giorni, di terzi)" in t and "HSTS: assente" in t)
    controlla("confronto: cookie comparso", "Cookie comparsi: traccia (terzo.example)." in t)
    controlla("confronto: dominio di terzi comparso", "Domini di terzi comparsi: terzo.example." in t)

    casi = [
        ("SPF che autorizza tutti", dominio(spf=["v=spf1 +all"]), "SPF", "Da correggere"),
        ("SPF senza chiusura", dominio(spf=["v=spf1 a mx"]), "SPF", "Da verificare"),
        ("due record SPF", dominio(spf=["v=spf1 -all", "v=spf1 ~all"]), "SPF", "Da correggere"),
        ("SPF non letto", dominio(spf=None), "SPF", "Da verificare"),
        ("DMARC di sola osservazione", dominio(dmarc=["v=DMARC1; p=none"]), "DMARC", "Da verificare"),
        ("DMARC parziale", dominio(dmarc=["v=DMARC1; p=reject; pct=10"]), "DMARC", "Da verificare"),
        ("DMARC con sp=reject ma p=none", dominio(dmarc=["v=DMARC1; sp=reject; p=none"]), "DMARC", "Da verificare"),
        ("certificato in scadenza", dominio(certificato={"host": "esempio.it", "scadenza": "2026-01-20", "emittente": "CA",
                                                       "errori": "None"}), "Certificato del sito", "Da verificare"),
        ("visita non riuscita", dominio(visita=None), "Cookie al primo caricamento", "Da verificare"),
        ("pagina non caricata", dominio(visita={"finale": "esempio.it", "caricamentoCompleto": False, "cookie": [],
                                                "terzi": []}), "Cookie al primo caricamento", "Da verificare"),
        ("dominio inesistente", dominio(risolto=False), "Dominio", "Da verificare"),
        ("certificato riletto da un filtro HTTPS", dominio(certificato={"host": "esempio.it", "scadenza": "2026-06-30",
            "emittente": "ESET SSL Filter CA", "errori": "None"}), "Certificato del sito", "Da verificare"),
    ]
    for nome, dati, chiave, atteso in casi:
        e, _ = esegui(dati, u)
        controlla(nome, e.get(chiave) == atteso)


PAGINA = """<!doctype html><title>prova</title><script>document.cookie = "da_script=VALORE-SCRIPT; max-age=86400";</script>
<img src="http://127.0.0.1:%d/terzo.gif"><p>prova</p>"""


class Sito(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        corpo = (PAGINA % self.server.server_port).encode() if self.path == "/" else b""
        self.send_response(200)
        self.send_header("Content-Type", "text/html" if self.path == "/" else "image/gif")
        if self.path == "/":
            self.send_header("Set-Cookie", "da_server=VALORE-SERVER; Path=/")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def log_message(self, *a):
        pass


def prova_visita(controlla, u):
    """Visita vera con Edge a un sito di prova acceso solo per questo controllo."""
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Sito)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        esito = os.path.join(u, "visita.txt")
        comando = os.path.join(u, "visita.ps1")
        with open(comando, "w", encoding="utf-8-sig") as h:
            h.write(f". '{os.path.join(QUI, 'esame-dominio.ps1')}'\n"
                    f"$v = Get-Visita 'http://localhost:{server.server_port}/'\n"
                    f"ConvertTo-RiassuntoVisita $v 'localhost' | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath '{esito}' -Encoding UTF8\n")
        subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", comando],
                       capture_output=True, timeout=180)
        with open(esito, encoding="utf-8-sig") as h:
            testo = h.read()
        v = json.loads(testo)
        nomi = sorted(c["nome"] for c in v["cookie"])
        controlla("visita: cookie da server e da script", nomi == ["da_script", "da_server"])
        controlla("visita: nessun valore dei cookie salvato", "VALORE-" not in testo)
        controlla("visita: terzo riconosciuto", v["terzi"] == ["127.0.0.1"])
        controlla("visita: pagina caricata", v["caricamentoCompleto"] is True)
    finally:
        server.shutdown()


def prova_variabili(controlla):
    """In PowerShell $v e $V sono la stessa variabile: nessuna variabile locale deve chiamarsi come gli esiti ($R, $C, $V, $I)."""
    import re
    for nome, funzione in (("verbale-postazione.ps1", "function Get-Esiti("), ("esame-dominio.ps1", "function Get-EsitiDominio(")):
        with open(os.path.join(QUI, nome), encoding="utf-8-sig") as h:
            testo = h.read()
        inizio = testo.index(funzione)
        corpo = testo[inizio:].split("\nfunction ")[0]
        sospetti = [l.strip() for l in corpo.splitlines()
                    if re.search(r"\$[rcviRCVI]\s*=(?!=)|foreach \(\$[rcviRCVI] in", l) and "$R = 'Regolare'" not in l]
        controlla(f"nessuna variabile maschera gli esiti in {nome}", not sospetti)


SCRIPT_RICHIESTI = ("verbale-finestra.ps1", "verbale-postazione.ps1", "esame-dominio.ps1")
LANCIATORI = {
    "Verbale della postazione.cmd": "verbale-finestra.ps1 ",
    "Avvia verbale.cmd": "verbale-postazione.ps1 ",
    "Avvia verbale come amministratore.cmd": "verbale-postazione.ps1 -ComeAmministratore",
    "Avvia esame di sito e posta.cmd": "verbale-postazione.ps1 -SoloDominio",
}


def prova_lanciatori(controlla, u):
    """Da dentro lo zip Windows estrae solo il file aperto: senza gli script il lanciatore avvisa e non avvia nulla.

    Al posto degli script veri ci sono script finti che scrivono in avviato.txt come sono stati chiamati."""
    finto = ("Set-Content -LiteralPath (Join-Path $PSScriptRoot 'avviato.txt') -Encoding UTF8 "
             "-Value ($MyInvocation.MyCommand.Name + ' ' + ($args -join ' '))")
    casi = [("senza script", ())] + [(f"senza {s}", tuple(x for x in SCRIPT_RICHIESTI if x != s)) for s in SCRIPT_RICHIESTI]
    avvisi = set()
    for n, (nome, atteso) in enumerate(LANCIATORI.items()):
        for k, (caso, presenti) in enumerate(casi + [("completo", SCRIPT_RICHIESTI)]):
            cartella = os.path.join(u, f"prova {n}{k} & con (segni)")
            os.mkdir(cartella)
            lanciatore = shutil.copy(os.path.join(QUI, nome), cartella)
            for s in presenti:
                with open(os.path.join(cartella, s), "w", encoding="utf-8-sig") as h:
                    h.write(finto)
            # come Esplora file: cmd /c con il percorso fra virgolette doppie
            r = subprocess.run(f'cmd.exe /d /c ""{lanciatore}""', stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
            uscita = r.stdout.decode("cp850", "replace")
            avviato = os.path.join(cartella, "avviato.txt")
            if caso == "completo":
                fine = time.time() + 20
                while not os.path.isfile(avviato) and time.time() < fine:
                    time.sleep(0.2)
                with open(avviato, encoding="utf-8-sig") if os.path.isfile(avviato) else io.StringIO() as h:
                    controlla(f"{nome}: con gli script avvia quello giusto", h.read().strip("\n") == atteso)
                controlla(f"{nome}: con gli script nessun avviso", "Estrai tutto" not in uscita)
            else:
                controlla(f"{nome}: {caso} avvisa e si ferma",
                          r.returncode == 1 and "Estrai tutto" in uscita and not os.path.isfile(avviato))
                avvisi.add(uscita)
    controlla("lanciatori: stesso avviso in tutti", len(avvisi) == 1)
    for nome in LANCIATORI:
        with open(os.path.join(QUI, nome), "rb") as h:
            b = h.read()
        controlla(f"{nome}: solo caratteri ASCII e righe CRLF", b.isascii() and b.count(b"\n") == b.count(b"\r\n"))


def prova_finestra(controlla, u):
    """Finestra grafica: anteprima disegnata da un verbale finto e un controllo vero ridotto a icona."""
    FIN = os.path.join(QUI, "verbale-finestra.ps1")
    _, _ = esegui(BUONO, u)
    dati = sorted(glob.glob(os.path.join(u, "*.json")))[-1]
    png = os.path.join(u, "anteprima.png")
    subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", FIN, "-Anteprima", png,
                    "-DaDati", dati], capture_output=True, timeout=120)
    controlla("finestra: anteprima disegnata", os.path.isfile(png) and os.path.getsize(png) > 20000)
    uscita = os.path.join(u, "dalla-finestra")
    esito = os.path.join(u, "esito-finestra.json")
    subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", FIN, "-Prova", esito,
                    "-Uscita", uscita], capture_output=True, timeout=600)
    try:
        with open(esito, encoding="utf-8-sig") as h:
            e = json.load(h)
    except OSError:
        e = {}
    controlla("finestra: controllo completato", e.get("titolo") == "Controllo completato")
    controlla("finestra: schede mostrate", e.get("schede", 0) >= 11)
    controlla("finestra: verbale nella cartella scelta", bool(e.get("docx")) and os.path.dirname(e["docx"]) == uscita and os.path.isfile(e["docx"]))


def main():
    falliti = []

    def controlla(nome, ok):
        print(("ok   " if ok else "NO   ") + nome)
        if not ok:
            falliti.append(nome)

    with tempfile.TemporaryDirectory() as u:
        e, t = esegui(BUONO, u)
        for c in ["Aggiornamenti", "Antivirus", "Firewall", "Cifratura del disco", "Avvio protetto (Secure Boot)",
                  "Blocco automatico dello schermo", "Account predefiniti"]:
            controlla(f"PC in ordine: {c} Regolare", e[c] == "Regolare")
        controlla("PC in ordine: Windows 11 solo informazione", e["Sistema operativo"] == "Informazione")
        controlla("primo verbale: nessun confronto", "Confronto con il verbale" not in t)
        controlla("righe a capo nel Word", "bloccate.\nPublic: attivo" in t)
        for frase in ["XtsAes256", "protettori: Tpm, RecoveryPassword", "Definizioni 1.2.3.4 del 09/01/2026",
                      "KB1111111 del 05/01/2026", "TPM", "Domain: attivo, connessioni in ingresso bloccate"]:
            controlla(f"dettaglio nel Word: {frase}", frase in t)

        conremoto = copy.deepcopy(BUONO)
        conremoto["pc"]["nome"] = "PC-REMOTO"
        conremoto["programmi"].append({"nome": "AnyDesk", "versione": "9.0", "editore": "Prova"})
        _, t = esegui(conremoto, u)
        controlla("accesso remoto riconosciuto", "Programmi di accesso remoto riconosciuti: AnyDesk 9.0." in t)
        e, t = esegui(cattivo(), u)
        for c in ["Sistema operativo", "Aggiornamenti", "Antivirus", "Firewall", "Cifratura del disco",
                  "Avvio protetto (Secure Boot)", "Account predefiniti"]:
            controlla(f"PC messo male: {c} Da correggere", e[c] == "Da correggere")
        controlla("PC messo male: blocco Da verificare", e["Blocco automatico dello schermo"] == "Da verificare")
        controlla("caratteri speciali nel Word", "Aggiornamento <di> prova & \"virgolette\"" in t)
        controlla("confronto presente", "Confronto con il verbale del 10/01/2026" in t)
        controlla("confronto: esito cambiato", "Antivirus: da 'Regolare' a 'Da correggere'." in t)
        controlla("confronto: versione nuova", "comparsi: Programma A 2.0." in t)
        controlla("confronto: versione tolta", "scomparsi: Programma A 1.0." in t)

        e, t = esegui(illeggibile(), u)
        for c in ["Aggiornamenti", "Antivirus", "Firewall", "Cifratura del disco", "Avvio protetto (Secure Boot)",
                  "Blocco automatico dello schermo", "Amministratori del PC", "Account predefiniti",
                  "Programmi installati"]:
            controlla(f"dati illeggibili: {c} Da verificare", e[c] == "Da verificare")
        controlla("dati illeggibili: nessun Regolare", "Regolare" not in e.values())
        controlla("dati illeggibili: nessuna appendice", "Appendice" not in t)

        casi = [
            ("Windows 10 LTSC da verificare", variante(pc={"sistema": "Windows 10 Enterprise LTSC", "build": 19044}),
             "Sistema operativo", "Da verificare"),
            ("firewall di terzi da verificare", variante(firewall=[{"nome": "Public", "attivo": False}]),
             "Firewall", "Da verificare"),
            ("blocco oltre 15 minuti", variante(blocco={"secondi": 1800}),
             "Blocco automatico dello schermo", "Da verificare"),
            ("blocco imposto da criterio", variante(blocco={"screensaverAttivo": False, "criterioSecondi": 300}),
             "Blocco automatico dello schermo", "Regolare"),
            ("salvaschermo senza password", variante(blocco={"conPassword": False}),
             "Blocco automatico dello schermo", "Da verificare"),
            ("antivirus sospeso", variante(wsc={"antivirus": 3}), "Antivirus", "Da correggere"),
            ("Defender: tempo reale spento", variante(difensore={"tempoReale": False}), "Antivirus", "Da correggere"),
            ("Defender: definizioni vecchie", variante(difensore={"aggiornate": "2025-12-01 07:00"}), "Antivirus", "Da verificare"),
            ("altro antivirus: Defender ignorato", variante(antivirus=["Altro Antivirus"], difensore={"tempoReale": False}),
             "Antivirus", "Regolare"),
            ("ESET e Defender passivo: esito dal Centro sicurezza", variante(antivirus=["ESET Security", "Windows Defender"],
                difensore={"tempoReale": False, "modalita": "Passive Mode"}), "Antivirus", "Regolare"),
            ("ESET registrato, Defender spento in modalità normale", variante(antivirus=["ESET Security", "Windows Defender"],
                difensore={"tempoReale": False, "modalita": "Normal"}), "Antivirus", "Regolare"),
            ("Defender passivo da solo: non si giudica", variante(difensore={"tempoReale": False, "modalita": "Passive Mode"}),
             "Antivirus", "Regolare"),
            ("firewall: ingresso consentito", variante(firewall=[{"nome": "Public", "attivo": True, "ingresso": "Allow"}]),
             "Firewall", "Da verificare"),
            ("ricerca aggiornamenti vecchia", variante(aggiornamenti={"ultimaRicerca": "2025-12-01 08:00"}),
             "Aggiornamenti", "Da verificare"),
            ("BitLocker: cifratura in corso", variante(disco={"volumi": [{"unita": "C:", "stato": "EncryptionInProgress",
                "protezione": "On", "percentuale": 40, "metodo": "XtsAes128", "protettori": ["Tpm"]}]}),
             "Cifratura del disco", "Da verificare"),
            ("BitLocker: cifrato ma sospeso", variante(disco={"volumi": [{"unita": "C:", "stato": "FullyEncrypted",
                "protezione": "Off", "percentuale": 100, "metodo": "XtsAes128", "protettori": ["Tpm"]}]}),
             "Cifratura del disco", "Da correggere"),
            ("BitLocker: volume dati scoperto", variante(disco={"volumi": [
                {"unita": "C:", "stato": "FullyEncrypted", "protezione": "On", "percentuale": 100, "metodo": "XtsAes128", "protettori": ["Tpm"]},
                {"unita": "D:", "stato": "FullyDecrypted", "protezione": "Off", "percentuale": 0, "metodo": "None", "protettori": []}]}),
             "Cifratura del disco", "Da verificare"),
            ("TPM assente", variante(tpm={"presente": False, "pronto": False, "versione": ""}), "TPM", "Da verificare"),
            ("blocco da schermo spento, rete e batteria", variante(blocco={"screensaverAttivo": False,
                "schermoSpento": {"rete": 600, "batteria": 300}}), "Blocco automatico dello schermo", "Regolare"),
            ("blocco solo a batteria", variante(blocco={"screensaverAttivo": False,
                "schermoSpento": {"rete": 0, "batteria": 300}}), "Blocco automatico dello schermo", "Da verificare"),
            ("blocco solo con la rete", variante(blocco={"screensaverAttivo": False,
                "schermoSpento": {"rete": 300, "batteria": 0}}), "Blocco automatico dello schermo", "Da verificare"),
            ("schermo spento senza password al risveglio", variante(blocco={"screensaverAttivo": False,
                "schermoSpento": {"rete": 600, "batteria": 600}, "passwordRisveglio": {"rete": 0, "batteria": 0}}),
             "Blocco automatico dello schermo", "Da verificare"),
        ]
        for nome, dati, chiave, atteso in casi:
            e, _ = esegui(dati, u)
            controlla(nome, e[chiave] == atteso)

    with tempfile.TemporaryDirectory() as u:
        # due PC con lo stesso nome Windows nella stessa cartella dei verbali
        esegui(BUONO, u)
        altro = cattivo()
        altro["pc"].update(seriale="SN2", modello="M2")
        _, t = esegui(altro, u)
        controlla("PC omonimo: nessun confronto con l'altro", "Confronto con il verbale" not in t)
        stesso = cattivo()
        stesso["data"] = "2026-01-12 09:00"
        _, t = esegui(stesso, u)
        controlla("PC omonimo: confronto con il proprio verbale", "Confronto con il verbale del 10/01/2026" in t)
    with tempfile.TemporaryDirectory() as u:
        # stesso PC, prima come amministratore e poi senza: la cifratura non risulta peggiorata
        esegui(BUONO, u)
        senza = copy.deepcopy(BUONO)
        senza["data"] = "2026-01-11 09:00"
        senza["eseguitoComeAmministratore"] = False
        senza["disco"] = {"unita": "C:", "volumi": None, "valoreShell": 1}
        senza["tpm"] = None
        _, t = esegui(senza, u)
        controlla("cambio di diritti spiegato", "cifratura del disco e TPM non si confrontano" in t)
        controlla("cambio di diritti: cifratura non confrontata", "Cifratura del disco: da" not in t)
    with tempfile.TemporaryDirectory() as u:
        prove_dominio(controlla, u)
    with tempfile.TemporaryDirectory() as u:
        prova_visita(controlla, u)

    prova_variabili(controlla)
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as u:
        prova_lanciatori(controlla, u)
    with tempfile.TemporaryDirectory() as u:
        prova_finestra(controlla, u)
    print("FALLITE:", len(falliti))
    return 1 if falliti else 0


if __name__ == "__main__":
    sys.exit(main())

# Sender nachspielen: Datei im echten Tempo in Schleife (Zeitsprung am Ende), einmal bricht die Verbindung ab
import http.server, time, threading
D=open('probe.ts','rb').read(); R=len(D)/40; n=0
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        global n; n+=1; me=n; s.send_response(200); s.send_header('Content-Type','video/mp2t'); s.end_headers()
        t=time.time(); sent=0; i=0
        try:
            while True:
                k=int((time.time()-t)*R)-sent
                if k>0:
                    c=D[i:i+k]; s.wfile.write(c); sent+=len(c); i=(i+len(c))%len(D)
                if me==1 and time.time()-t>60: return
                time.sleep(.05)
        except Exception: pass
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8099),H).serve_forever()

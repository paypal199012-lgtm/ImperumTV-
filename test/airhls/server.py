# Sender nachspielen: Datei im echten Tempo in Schleife, am Anfang wie beim Anbieter ein Schwung voraus
import http.server, time
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        D=open(s.path.split('/')[-1],'rb').read(); R=len(D)/40
        s.send_response(200); s.send_header('Content-Type','video/mp2t'); s.end_headers()
        t=time.time(); sent=0; i=0
        try:
            while True:
                k=int((time.time()-t+8)*R)-sent
                if k>0:
                    c=D[i:i+min(k,200000)]; s.wfile.write(c); sent+=len(c); i=(i+len(c))%len(D)
                time.sleep(.02)
        except Exception: pass
    def log_message(s,*a): pass
import socket; socket.getfqdn=lambda *a: 'localhost'
http.server.ThreadingHTTPServer(('127.0.0.1',8099),H).serve_forever()

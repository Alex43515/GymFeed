"""Gives test videos to the emulator and stores what it sends back."""
import http.server
import os
import re
import sys

root = os.path.abspath(sys.argv[1])
os.makedirs(os.path.join(root, 'out'), exist_ok=True)


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args):
        super().__init__(*args, directory=root)

    def do_POST(self):
        text = self.rfile.read(int(self.headers['Content-Length'])).decode()
        with open(os.path.join(root, 'trial.log'), 'a') as file:
            file.write(text + '\n')
        self.send_response(204)
        self.end_headers()

    def do_PUT(self):
        name = self.path.lstrip('/')
        if not re.fullmatch(r'[a-z0-9]+\.mp4', name):
            self.send_error(400)
            return
        left = int(self.headers['Content-Length'])
        with open(os.path.join(root, 'out', name), 'wb') as file:
            while left:
                part = self.rfile.read(min(left, 1 << 20))
                if not part:
                    break
                file.write(part)
                left -= len(part)
        self.send_response(204)
        self.end_headers()


http.server.ThreadingHTTPServer(('127.0.0.1', 8099), Handler).serve_forever()

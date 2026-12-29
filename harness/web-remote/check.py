import json
import re
import secrets
import select
import socket
import subprocess
import sys
import time
from contextlib import ExitStack
from urllib.parse import urlsplit


def check(ok, reason):
    if not ok:
        raise SystemExit("Web remote: " + reason)


def signal(cmd, **kw):
    process.stdin.write(json.dumps(dict(cmd=cmd, **kw)) + '\n')
    process.stdin.flush()
    check(select.select([process.stdout], [], [], 10)[0], 'server command timed out: ' + cmd)
    line = process.stdout.readline()
    check(line, 'server exited during ' + cmd)
    return line.strip()


def start(**kw):
    global host, port
    url = urlsplit(signal("start", **kw))
    check(url.hostname == '127.0.0.1', 'expected loopback')
    host, port = url.netloc, url.port


def connect():
    return socket.create_connection(('127.0.0.1', port), timeout=5)


def raw(request, status):
    with connect() as sock:
        sock.sendall(request)
        with sock.makefile('rb') as reader:
            data = reader.read().decode()
    check(data.startswith('HTTP/1.1 %d ' % status), f'expected HTTP {status}, got {data.splitlines()[:1]}')
    return data


mutation = 'X-Retrine-Remote: 1\r\nContent-Type: application/json\r\n'


def http(route, status, headers='', body=None, csrf=mutation):
    method = 'GET' if body is None else 'POST'
    payload = b'' if body is None else json.dumps(body).encode()
    if payload:
        headers += csrf + f'Content-Length: {len(payload)}\r\n'
    return raw(f'{method} {route} HTTP/1.1\r\nHost: {host}\r\n{headers}\r\n'.encode() + payload, status)


def stream(headers):
    sock = connect()
    sock.sendall(f'GET /api/events HTTP/1.1\r\nHost: {host}\r\n{headers}\r\n'.encode())
    reader = sock.makefile('rb')
    sock.close()
    check(reader.readline().startswith(b'HTTP/1.1 200 '), 'event status')
    while (line := reader.readline()) != b'\r\n':
        check(line, 'incomplete event headers')
    return reader


def event(reader):
    check(reader.readline() == b'event: state\n', 'unexpected SSE event')
    line = reader.readline()
    check(line.startswith(b'data: ') and reader.readline() == b'\n', 'SSE injection')
    return json.loads(line[6:])


def viewers(count, transitions, requests=0, fire=False):
    deadline = time.monotonic() + 5
    while True:
        result = signal('viewers', fire=fire)
        streams, timer, changes, observer, reader, lyrics = map(int, result.split())
        if streams == count and changes >= transitions:
            break
        check(time.monotonic() < deadline, 'viewer transition timed out: ' + result)
    check(changes == transitions and lyrics == requests, 'unexpected viewer or lyric demand: ' + result)
    check(timer == observer == reader == bool(count), 'heartbeat/feed/reader lifetime: ' + result)


def test():
    baseline = signal('sockets')
    check(baseline == '0', 'listener before enable')
    code = secrets.token_urlsafe()
    with socket.socket() as busy:
        busy.bind(('127.0.0.1', 0))
        busy.listen()
        check(signal('start', port=busy.getsockname()[1], code=code).startswith('error '), 'bind failure')
    start(code=code)
    viewers(0, 0)
    for field in ['', 'Host: invalid\r\n', f'Host: {host}\r\nHost: {host}\r\n', f'Host: {host}\r\n more\r\n']:
        raw(f'GET / HTTP/1.1\r\n{field}\r\n'.encode(), 403)
    raw(b'GET / HTTP/1.1\r\nX:'.ljust(8192, b'x'), 431)
    http('/api/auth', 413, mutation + 'Content-Length: 4097\r\n')
    page = http('/', 200)
    raw(f'GET / HTTP/1.1\r\nHost: localhost:{port}\r\n\r\n'.encode(), 200)
    for literal in ["default-src 'none'; script-src 'self'; style-src 'self'", "connect-src 'self'; frame-ancestors 'none'",
                    "base-uri 'none'; form-action 'none'", 'X-Content-Type-Options: nosniff', 'X-Frame-Options: DENY',
                    'Referrer-Policy: no-referrer', 'Cache-Control: no-store']:
        check(literal in page, 'missing ' + literal)
    for literal in ['unsafe-inline', 'unsafe-eval', 'Access-Control-Allow-Origin', 'Test Artist', 'forged']:
        check(literal not in page, 'unsafe static page')
    http('/app.css', 200)
    js = http('/app.js', 200)
    check(not re.search(r'innerHTML|outerHTML|insertAdjacentHTML|document\.write|\beval\b|\bFunction\b', js), 'unsafe DOM sink')
    for route in ['/api/state', '/api/artwork', '/api/events']:
        http(route, 401)
    http('/api/state?token=' + code, 401)
    http('/api/control', 401, body={'action': 'play'})
    for route in ['/api/auth', '/api/logout', '/api/control']:
        http(route, 405)
        http(route, 403, 'Origin: http://other.invalid\r\n', {})
        http(route, 403, 'Sec-Fetch-Site: cross-site\r\n', {})
        http(route, 403, body={}, csrf='Content-Type: application/json\r\n')
        http(route, 415, body={}, csrf=mutation.replace('application/json', 'application/jsonp'))
    login = http('/api/auth', 204, f'Origin: http://{host}\r\nSec-Fetch-Site: same-origin\r\n', {'passcode': code})
    session = re.search(r'Set-Cookie: retrine_remote_session=([^;]+); HttpOnly; SameSite=Strict; Path=/\r\n', login)
    check(session, 'session attributes')
    cookie = 'Cookie: retrine_remote_session=' + session[1] + '\r\n'
    http('/api/state', 200, 'Authorization: Bearer ' + session[1] + '\r\n')
    http('/api/artwork', 302, 'Authorization: Bearer ' + code + '\r\n')
    signal('permanentReader', value=True)
    state = json.loads(http('/api/state', 200, cookie).split('\r\n\r\n')[1])
    check(state['track']['artist'] == 'Test Artist' and state['track']['trackID'] == 'trackID', 'metadata')
    check(state['queue'][0]['uid'] == 'occurrence' and state['queue'][0]['artwork'] == 'https://i.scdn.co/image/test', 'queue')
    check(state['durationMs'] == 121000 and state['positionMs'] == 1200 and state['playbackSpeed'] == 1.25 and
          state['volume'] == 0.5 and state['isPlaying'], 'playback timing')
    lyrics = state['lyrics']
    row = lyrics['lines'][0]
    check(lyrics['timing'] == 'words' and lyrics['delayMs'] == -30 and row['words'][0]['start'] == 1100 and
          row['backing']['text'] == 'Backing' and row['translation'] == 'Translation' and row['pronunciation'] == 'Reading' and
          row['align'] == 'trailing', 'timed lyrics')
    signal('permanentReader', value=False)
    viewers(0, 0)
    with stream(cookie) as feed:
        first = event(feed)
        check(first['track']['title'] == 'title\r\n\nevent: forged' and
              first['lyrics']['lines'][0]['text'] == 'word\n\ndata: forged', 'newline round-trip')
        viewers(1, 1, fire=True)
        check(feed.readline() == b': heartbeat\n' and feed.readline() == b'\n', 'missing heartbeat')
        with stream(cookie) as other:
            event(other)
            event(feed)
            viewers(2, 1)
        viewers(1, 1)
        signal('title')
        check(event(feed)['track']['title'] == 'updated', 'state push')
        signal('lyrics')
        check(event(feed)['lyrics']['lines'][0]['translation'] == 'changed', 'lyrics push')
        http('/api/logout', 204, cookie, {})
        check(not feed.read(1), 'logout did not end SSE')
    viewers(0, 2)
    auth = 'Authorization: Bearer ' + code + '\r\n'
    signal('deleteImport')
    check(not json.loads(http('/api/state', 200, auth).split('\r\n\r\n')[1])['lyrics']['lines'], 'deleted import before SSE reconnect')
    viewers(0, 2)
    http('/api/artwork', 302, auth)
    http('/api/control', 204, auth, dict(action='play'))
    viewers(0, 2)
    with stream(auth) as feed:
        event(feed)
        viewers(1, 3, requests=1)
    viewers(0, 4, requests=1)
    http('/api/state', 401, cookie)
    cookies = []
    for _ in range(17):
        login = http('/api/auth', 204, body={'passcode': code})
        cookies.append('Cookie: ' + login.split('Set-Cookie: ')[1].split(';')[0] + '\r\n')
    http('/api/state', 401, cookies[0])
    http('/api/state', 200, cookies[1])
    http('/api/logout', 204, cookies[8], {})
    http('/api/state', 401, cookies[8])
    http('/api/state', 200, cookies[-1])
    with ExitStack() as clients:
        for _ in range(4):
            event(clients.enter_context(stream(auth)))
        http('/api/events', 503, auth)
        for _ in range(4):
            clients.enter_context(connect())
        with connect() as excess:
            check(not excess.recv(1), 'connection cap')
    for action, data, expected in [
        ('toggle', {}, 'pause'), ('pause', {}, 'pause'), ('play', {}, 'play'), ('previous', {}, 'previous'), ('next', {}, 'next'),
        ('seek', {'positionMs': 3500}, 'seek 3.50'), ('seek', {'positionMs': 150000}, 'seek 121.00'),
        ('volume', {'step': 'up'}, 'up'), ('volume', {'step': 'down'}, 'down'), ('volume', {'level': -2}, 'volume 0.00'),
        ('volume', {'level': 2}, 'volume 1.00'),
        ('playQueue', {'index': 0, 'uid': 'occurrence', 'uri': 'spotify:track:test'}, 'playQueue')
    ]:
        http('/api/control', 204, auth, dict(action=action, **data))
        check(signal('last') == expected, action + ' dispatch')
    http('/api/control', 409, auth, dict(action='playQueue', index=0, uid='old', uri='spotify:track:test'))
    http('/api/control', 409, auth, dict(action='seek', positionMs='1'))
    new = http('/api/auth', 204, body={'passcode': code})
    cookie = 'Cookie: ' + new.split('Set-Cookie: ')[1].split(';')[0] + '\r\n'
    with stream(cookie) as feed:
        event(feed)
        start(port=port, code=secrets.token_urlsafe())
        check(not feed.read(1), 'rotation did not close SSE')
    http('/api/state', 401, cookie)
    for _ in range(5):
        http('/api/auth', 401, body={'passcode': code})
    check('Retry-After: ' in http('/api/auth', 429, body={'passcode': code}), 'missing rate limit')
    http('/api/state', 429, auth)
    for action in ['stop', 'stop', 'stop', 'release']:
        start(port=port)
        http('/api/state', 200)
        http('/api/control', 204, body={'action': 'next'})
        with stream('') as feed, connect() as idle:
            event(feed)
            idle.sendall(b'GET / HTTP/1.1\r\n')
            http('/', 200)
            signal(action)
            check(not feed.read(1) and not idle.recv(1), 'teardown left open clients')
        deadline = time.monotonic() + 5
        while signal('sockets') != baseline:
            check(time.monotonic() < deadline, 'socket leak')
    print('Web remote: LAN, HTTP, auth, state, SSE, controls and teardown passed')


with subprocess.Popen(sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as process:
    try:
        test()
    finally:
        process.stdin.close()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            raise
    check(process.returncode == 0, 'fixture exit')

#!/usr/bin/env python3
"""Verify bundled SDK transport, real shell execution and session persistence offline."""
import base64
import json
import os
import select
import subprocess
import sys
import tempfile
import time
from pathlib import Path

engine = str(Path(sys.argv[1]).resolve())
with tempfile.TemporaryDirectory(prefix='omp-desktop-integration-') as temp:
    root = Path(temp)
    env = {k: v for k, v in os.environ.items() if not (k.endswith('_API_KEY') or k.endswith('_TOKEN') or k.startswith(('OMP_PROFILE', 'PI_PROFILE', 'ANTHROPIC_', 'OPENAI_', 'CLAUDE_')))}
    env['PI_CODING_AGENT_DIR'] = str(root / 'Agent')
    env['OMP_DESKTOP_ROOT'] = str(root / 'Data')
    env['PI_NATIVES_DIR'] = str(root / 'Data/Natives')
    def start(session=None):
        args = [engine, '--workspace', str(root), '--approval', 'write']
        if session:
            args.extend(['--session', session])
        return subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, bufsize=0)
    def request(process, kind, **fields):
        identifier = kind + '-' + str(time.monotonic_ns())
        payload = json.dumps({'type': kind, 'id': identifier, **fields}).encode()
        data = memoryview(payload + b'\n')
        while data:
            written = process.stdin.write(data)
            if not written:
                raise RuntimeError('Embedded engine input closed')
            data = data[written:]
        process.stdin.flush()
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            readable, _, _ = select.select([process.stdout, process.stderr], [], [], 1)
            for stream in readable:
                data = os.read(stream.fileno(), 65536)
                if not data or stream is process.stderr:
                    continue
                buffered = getattr(process, '_desktop_buffer', b'') + data
                lines = buffered.split(b'\n')
                process._desktop_buffer = lines.pop()
                for line in lines:
                    try:
                        frame = json.loads(line)
                    except ValueError:
                        continue
                    if frame.get('type') == 'rpc_chunk':
                        chunks = getattr(process, '_desktop_chunks', bytearray())
                        chunks.extend(base64.b64decode(frame['data']))
                        process._desktop_chunks = chunks
                        if frame['index'] + 1 < frame['count']:
                            continue
                        assert len(chunks) == frame['byteLength'], 'Truncated engine frame'
                        frame = json.loads(chunks)
                        process._desktop_chunks = bytearray()
                    if frame.get('id') == identifier and frame.get('type') == 'response':
                        if not frame.get('success'):
                            raise RuntimeError(f'{kind} rejected: {frame.get("error")}')
                        return frame.get('data', {})
            if process.poll() is not None:
                raise RuntimeError(f'Embedded SDK host exited during {kind}: {process.returncode}')
        raise TimeoutError(f'No embedded SDK response for {kind}')
    def stop(process):
        process.stdin.close()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
    process = start()
    try:
        request(process, 'negotiate_protocol', protocolVersion=2)
        state = request(process, 'get_state')
        assert state.get('sessionId'), 'SDK did not create an application-owned session'
        assert not request(process, 'get_messages').get('messages'), 'Fresh desktop session leaked existing history'
        result = request(process, 'bash', command="printf 'desktop-source-sdk' > integration.txt; cat integration.txt")
        assert result.get('exitCode') == 0 and 'desktop-source-sdk' in result.get('output', ''), 'Embedded shell or output bridge failed'
        assert (root / 'integration.txt').read_text() == 'desktop-source-sdk', 'Embedded shell did not execute in the selected workspace'
        large = request(process, 'bash', command="printf 'chunk-transport-ok' #" + 'x' * 1_100_000)
        assert large.get('exitCode') == 0 and 'chunk-transport-ok' in large.get('output', ''), 'Large request was truncated'
        history = request(process, 'get_messages')
        assert history.get('messages'), 'Shell messages were not returned by chunked history transport'
        request(process, 'set_session_name', name='Desktop SDK persistence probe')
        state = request(process, 'get_state')
        session = state.get('sessionFile')
        assert session and Path(session).is_file(), 'SDK session was not persisted: ' + json.dumps({'sessionFile': session, 'sessionId': state.get('sessionId'), 'sessionName': state.get('sessionName'), 'files': [str(p.relative_to(root)) for p in root.rglob('*.jsonl')]})
        session_id = state['sessionId']
    finally:
        stop(process)
    process = start(session)
    try:
        restored = request(process, 'get_state')
        assert restored.get('sessionId') == session_id, 'SDK host resumed a different session'
        assert restored.get('sessionName') == 'Desktop SDK persistence probe', 'SDK lost the persisted session title'
    finally:
        stop(process)
print('Embedded source SDK integration passed: independent session, shell, persistence, resume.')

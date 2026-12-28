#!/usr/bin/env python3
"""Stops a watch bundle that carries more than it may: any key but the public one.

  wear_bundle_check.py <aab> [signed]
Prints no key, because the log is public.
"""
import base64
import json
import re
import sys
import zipfile

JWT = re.compile(rb'eyJ[A-Za-z0-9_-]{10,}\.(eyJ[A-Za-z0-9_-]{10,})\.[A-Za-z0-9_-]{10,}')
SECRET = re.compile(rb'sb_secret_|sbp_[a-f0-9]{20}|service_role|-----BEGIN [A-Z ]*PRIVATE KEY|sk_live_|AIza[0-9A-Za-z_-]{35}|xox[bp]-|gh[pousr]_[A-Za-z0-9]{30}')


def main(path, *more):
    public = 0
    with zipfile.ZipFile(path) as bundle:
        names = bundle.namelist()
        for name in names:
            data = bundle.read(name)
            if SECRET.search(data):
                sys.exit(f'::error::{name} looks as if it holds a secret.')
            for claims in JWT.findall(data):
                role = json.loads(base64.urlsafe_b64decode(claims + b'=' * (-len(claims) % 4))).get('role')
                if role != 'anon':
                    sys.exit(f'::error::{name} holds a key that is not the public one.')
                public += 1
            public += len(re.findall(rb'sb_publishable_[A-Za-z0-9_-]{10,}', data))
    if not public:
        sys.exit('::error::The public key is missing, so the watch could not read anything.')
    if 'signed' in more and not any(re.fullmatch(r'META-INF/[^/]+\.(RSA|EC|DSA)', n) for n in names):
        sys.exit('::error::The bundle is not signed.')
    print(f'{len(names)} files, one kind of key: the public one.' + (' Signed.' if 'signed' in more else ''))


if __name__ == '__main__':
    main(*sys.argv[1:])

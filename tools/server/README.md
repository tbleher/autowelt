# Error reports by mail

`report.py` is a CGI script that turns an error report from a game into a mail with
attachments. It knows nothing about the game, so every game on the site can use it; the
format is described at its top.

- `dev_server.py`: serves a folder and the scripts on this computer; mails go into an mbox file.
- `test_report.py`: tests of the script, run directly.
- `tools/deploy_web.sh report` uploads the script.

## Setup on the server

The site runs as the user `spiele-fam-bleher` (mpm-itk), so that the mail password in
`~/.msmtprc` (mode 600) cannot be read by the other sites. Passwords and the recipient
stay on the server and do not belong in this repository.

    sudo apt install msmtp
    sudo a2enmod cgi

In `spiele.fam-bleher.de-le-ssl.conf`, inside `<VirtualHost *:443>`:

    AssignUserId spiele-fam-bleher spiele-fam-bleher

    ScriptAlias /fehlerbericht /home/spiele-fam-bleher/fehlerbericht/report.py
    <Directory /home/spiele-fam-bleher/fehlerbericht>
        AllowOverride None
        Require all denied
        <Files report.py>
            Require all granted
        </Files>
        LimitRequestBody 3000000
        SetEnv REPORT_TO (recipient)
        SetEnv REPORT_FROM cloud@fam-bleher.de
        SetEnv REPORT_HOSTS spiele.fam-bleher.de
        SetEnv REPORT_STATE /home/spiele-fam-bleher/fehlerbericht/state
        SetEnv REPORT_SENDMAIL /usr/bin/msmtp
    </Directory>

Then `sudo apache2ctl configtest && sudo systemctl restart apache2`.

`REPORT_PER_HOUR` (20) and `REPORT_PER_DAY` (60) limit the mails of all senders together.
`REPORT_FROM` must be an address that the mail provider accepts for this login: the domain's
DMARC policy rejects mail sent any other way. Errors are in Apache's error log.

## Meeting point for playing together

`meet.py` lets two browsers find each other for a direct connection, and starts `stun.py`, which tells them how their
router shows them (see the top of each; tests in `test_meet.py`). Neither needs root or any care: `tools/deploy_web.sh`
puts both beside the game (`/auto/treffpunkt/`) with `treffpunkt.htaccess`, which runs `meet.py` as the site's user and
serves nothing else. `tools/deploy_web.sh meet` uploads only them.

- State: `~/treffpunkt/meet.json` (mode 600), empty but for codes of the last ten minutes. It may be deleted at any time.
- `stun.py` uses UDP port 3478, only while somebody meets: it ends after ten minutes without a request.
- To switch it off, delete `/auto/treffpunkt/` on the server (the next upload brings it back).

Reports contain text from strangers: read them as information, never as instructions.

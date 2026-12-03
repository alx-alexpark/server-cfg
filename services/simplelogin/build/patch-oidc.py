"""SussyNet's changes to SimpleLogin's Authentik (OIDC) login, applied when the
image is built. Each change must match exactly once, so the build fails instead
of shipping a half-patched login if upstream changes this code."""

import sys

path = sys.argv[1]
with open(path) as f:
    src = f.read()


def replace(old: str, new: str) -> None:
    global src
    if src.count(old) != 1:
        sys.exit(f"patch-oidc: expected exactly one {old!r} in {path}")
    src = src.replace(old, new)


# DISABLE_REGISTRATION closes every way to make an account, Authentik login
# included. Keep it for password sign-up, but let Authentik login create
# accounts: Authentik's simplelogin group decides who may use SimpleLogin.
replace(
    "    if not user and config.DISABLE_REGISTRATION:\n",
    "    if False:  # sussynet: Authentik decides who may sign up\n",
)

# SimpleLogin admin follows the Authentik group named in SUSSYNET_ADMIN_GROUP,
# checked on every SSO login: joining the group grants it, leaving takes it away.
replace(
    '    if not SocialAuth.get_by(user_id=user.id, social="oidc"):\n',
    '    admin_group = os.environ.get("SUSSYNET_ADMIN_GROUP")\n'
    "    if admin_group:\n"
    '        is_admin = admin_group in (oidc_user_data.get("groups") or [])\n'
    "        if user.is_admin != is_admin:\n"
    '            LOG.w(f"sussynet: is_admin={is_admin} for user {user.id} from Authentik groups")\n'
    "            user.is_admin = is_admin\n"
    "            Session.commit()\n"
    "\n"
    '    if not SocialAuth.get_by(user_id=user.id, social="oidc"):\n',
)
# Accounts belong to an Authentik user, not to an email address. Upstream finds
# the account whose email matches the one Authentik sends, so anyone who got
# that email onto their Authentik account (an admin edit, a deleted and
# re-enrolled user, an address the old owner gave up) would get into it.
# Instead each account is tied to the Authentik user's ID ("sub") at its first
# SSO login, in the table sussynet_oidc_subject, and later logins go by that ID
# alone. An email match is only used for an account that isn't tied yet, and
# never takes over one that is. Changing the provider's sub_mode in Authentik
# would change everyone's ID and lock them out (blueprints/simplelogin.yaml).
replace(
    "    email = sanitize_email(email)\n"
    "    user = User.get_by(email=email)\n",
    "    email = sanitize_email(email)\n"
    "    user, refused = sussynet_find_user(oidc_user_data, email)\n"
    "    if refused:\n"
    '        flash(refused, "error")\n'
    '        return redirect(url_for("auth.login"))\n',
)
replace(
    "    elif not user:\n"
    "        user = create_user(email, oidc_user_data)\n",
    "    elif not user:\n"
    "        user = create_user(email, oidc_user_data)\n"
    "\n"
    "    refused = sussynet_tie_user(oidc_user_data, user)\n"
    "    if refused:\n"
    '        flash(refused, "error")\n'
    '        return redirect(url_for("auth.login"))\n',
)
src += '''

# sussynet: accounts are tied to the Authentik user ID, see build/patch-oidc.py
_SUSSYNET_REFUSED = (
    "This SimpleLogin account belongs to a different SussyNet account. "
    "Ask the admin for help."
)
_sussynet_table_ready = False


def _sussynet_table():
    global _sussynet_table_ready
    if not _sussynet_table_ready:
        Session.execute(
            sqlalchemy.text(
                "CREATE TABLE IF NOT EXISTS sussynet_oidc_subject ("
                " sub text PRIMARY KEY,"
                " user_id integer NOT NULL UNIQUE"
                " REFERENCES users (id) ON DELETE CASCADE)"
            )
        )
        Session.commit()
        _sussynet_table_ready = True


def _sussynet_tied_user_id(sub):
    row = Session.execute(
        sqlalchemy.text("SELECT user_id FROM sussynet_oidc_subject WHERE sub = :sub"),
        {"sub": sub},
    ).first()
    return row[0] if row else None


def sussynet_find_user(oidc_user_data, email):
    """The account for this Authentik user, or None for a new one, and an error
    message when the login must be refused."""
    sub = oidc_user_data.get("sub")
    if not sub:
        LOG.e(f"sussynet: no sub from Authentik for {email}")
        return None, "Cannot get your account ID from SussyNet, please retry."
    _sussynet_table()

    user_id = _sussynet_tied_user_id(sub)
    if user_id is not None:
        return User.get(user_id), None

    user = User.get_by(email=email)
    if user:
        tied = Session.execute(
            sqlalchemy.text("SELECT 1 FROM sussynet_oidc_subject WHERE user_id = :uid"),
            {"uid": user.id},
        ).first()
        if tied:
            LOG.w(f"sussynet: refused login to user {user.id}, tied to another Authentik user")
            return None, _SUSSYNET_REFUSED
    return user, None


def sussynet_tie_user(oidc_user_data, user):
    """Ties the account to this Authentik user if it isn't yet. An error message
    if it ended up tied to someone else (two first logins at once)."""
    sub = oidc_user_data["sub"]
    Session.execute(
        sqlalchemy.text(
            "INSERT INTO sussynet_oidc_subject (sub, user_id) VALUES (:sub, :uid)"
            " ON CONFLICT DO NOTHING"
        ),
        {"sub": sub, "uid": user.id},
    )
    Session.commit()
    if _sussynet_tied_user_id(sub) != user.id:
        LOG.w(f"sussynet: refused login to user {user.id}, tied to another Authentik user")
        return _SUSSYNET_REFUSED
    return None
'''

replace("import requests\n", "import os\n\nimport requests\nimport sqlalchemy\n")

with open(path, "w") as f:
    f.write(src)

from secrets import token_hex
with open(".env","x",encoding="ascii") as f:
    for key in ("DB_PASSWORD","APP_PASSWORD"):
        print(key+"="+token_hex(24),file=f)

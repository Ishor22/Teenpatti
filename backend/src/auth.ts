import { createHmac, timingSafeEqual, randomUUID } from 'node:crypto';

/**
 * Signed session tokens: base64url(payload).base64url(HMAC-SHA256).
 * The secret must come from the environment (TP_AUTH_SECRET); it is never committed.
 */
export interface SessionClaims {
  readonly userId: string;
  readonly issuedAt: number;
}

export class TokenService {
  constructor(private readonly secret: string, private readonly maxAgeMs = 30 * 24 * 3600 * 1000) {
    if (secret.length < 32) throw new Error('TP_AUTH_SECRET must be at least 32 characters');
  }

  issue(userId: string, now = Date.now()): string {
    const payload = Buffer.from(JSON.stringify({ userId, issuedAt: now })).toString('base64url');
    return `${payload}.${this.sign(payload)}`;
  }

  verify(token: string, now = Date.now()): SessionClaims | null {
    const dot = token.indexOf('.');
    if (dot <= 0) return null;
    const payload = token.slice(0, dot);
    const sig = token.slice(dot + 1);
    const expected = this.sign(payload);
    const a = Buffer.from(sig);
    const b = Buffer.from(expected);
    if (a.length !== b.length || !timingSafeEqual(a, b)) return null;
    try {
      const claims = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8')) as SessionClaims;
      if (typeof claims.userId !== 'string' || typeof claims.issuedAt !== 'number') return null;
      if (now - claims.issuedAt > this.maxAgeMs) return null;
      return claims;
    } catch {
      return null;
    }
  }

  private sign(payload: string): string {
    return createHmac('sha256', this.secret).update(payload).digest('base64url');
  }
}

export function newUserId(): string {
  return randomUUID();
}

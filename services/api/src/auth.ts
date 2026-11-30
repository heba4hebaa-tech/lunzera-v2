import type { NextFunction, Request, Response } from 'express';
import jwt from 'jsonwebtoken';
import { config } from './config';
import { hasAdminAccess } from './access.policy';

export type AuthUser = { id: string; userType: string; version?: number };
declare global {
  namespace Express {
    interface Request { authUser?: AuthUser; authVersion?: number }
  }
}

export function signAccessToken(user: AuthUser): string {
  return jwt.sign({ sub: user.id, userType: user.userType, ver: user.version ?? 0 }, config.jwtSecret, {
    expiresIn: config.jwtExpiresIn as jwt.SignOptions['expiresIn']
  });
}

export function requireAuth(req: Request, res: Response, next: NextFunction) {
  const header = req.header('authorization');
  if (!header?.startsWith('Bearer ')) {
    return res.status(401).json({ success: false, message: 'يلزم تسجيل الدخول.' });
  }
  try {
    const payload = jwt.verify(header.slice(7), config.jwtSecret) as jwt.JwtPayload;
    if (typeof payload.sub !== 'string' || typeof payload.userType !== 'string') {
      return res.status(401).json({ success: false, message: 'رمز الدخول غير صالح.' });
    }
    req.authUser = { id: payload.sub, userType: payload.userType };
    req.authVersion = typeof payload.ver === 'number' ? payload.ver : 0;
    return next();
  } catch {
    return res.status(401).json({ success: false, message: 'انتهت صلاحية الجلسة أو الرمز غير صالح.' });
  }
}

export function requireAdmin(req: Request, res: Response, next: NextFunction) {
  if (!req.authUser || !hasAdminAccess(req.authUser.userType)) {
    return res.status(403).json({ success: false, message: 'ليست لديك صلاحية لتنفيذ هذا الإجراء.' });
  }
  return next();
}

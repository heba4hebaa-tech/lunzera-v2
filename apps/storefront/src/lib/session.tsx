'use client';

// جلسة العميل: نفس مفاتاح shop_mobile (lunzera_auth_token / lunzera_auth_user).

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from 'react';
import { clearSession, getToken, getUser, saveSession, type SessionUser } from './api';

type SessionContextValue = {
  token: string | null;
  user: SessionUser | null;
  ready: boolean;
  isLoggedIn: boolean;
  login: (token: string, user: SessionUser) => void;
  logout: () => void;
};

const SessionContext = createContext<SessionContextValue | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const [token, setToken] = useState<string | null>(null);
  const [user, setUser] = useState<SessionUser | null>(null);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    setToken(getToken());
    setUser(getUser());
    setReady(true);
  }, []);

  const login = useCallback((newToken: string, newUser: SessionUser) => {
    saveSession(newToken, newUser);
    setToken(newToken);
    setUser(newUser);
  }, []);

  const logout = useCallback(() => {
    clearSession();
    setToken(null);
    setUser(null);
  }, []);

  const value: SessionContextValue = {
    token,
    user,
    ready,
    isLoggedIn: Boolean(token),
    login,
    logout,
  };

  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}

export function useSession(): SessionContextValue {
  const ctx = useContext(SessionContext);
  if (!ctx) throw new Error('useSession must be used inside SessionProvider');
  return ctx;
}

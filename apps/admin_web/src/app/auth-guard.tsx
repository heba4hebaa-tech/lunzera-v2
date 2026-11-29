"use client";

import { useEffect } from "react";
import { usePathname, useRouter } from "next/navigation";

const TOKEN_KEY = "lunzera-admin-token";
const PUBLIC_PATHS = ["/", "/change-password"];

export default function AuthGuard() {
  const pathname = usePathname();
  const router = useRouter();
  useEffect(() => {
    if (PUBLIC_PATHS.includes(pathname)) return;
    if (!sessionStorage.getItem(TOKEN_KEY)) router.replace("/");
  }, [pathname, router]);
  return null;
}

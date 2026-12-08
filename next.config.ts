import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // A self-contained server (.next/standalone) so the Docker image carries only what the app needs, not all of node_modules
  output: "standalone",
  reactStrictMode: true,
  compress: true,
  poweredByHeader: false,
  // No caching, whichever service hosts the app: nothing is kept in memory between requests ...
  cacheMaxMemorySize: 0,
  experimental: {
    // ... and the browser's in-app navigation cache is switched off for dynamic pages
    staleTimes: { dynamic: 0 },
    authInterrupts: true,
    optimizePackageImports: ["lucide-react", "date-fns", "recharts", "@radix-ui/react-select"],
    // Keep sharp/libvips memory bounded on a 512 MB server so concurrent /_next/image requests don't OOM or stall.
    imgOptConcurrency: 1,
    imgOptOperationCache: false,
    imgOptSequentialRead: true,
    // Inline the small (~31 KB) Tailwind stylesheet into <head> to eliminate the render-blocking CSS round-trip.
    inlineCss: true,
  },
  typescript: {
    ignoreBuildErrors: true,
  },
  images: {
    // Serve images directly instead of via /_next/image: Vercel's image optimizer is metered and returns
    // HTTP 402 (OPTIMIZED_IMAGE_REQUEST_PAYMENT_REQUIRED) on any cache miss once the free quota is exhausted,
    // and uploaded photos are already compressed to WebP on save (and cached immutably at the edge).
    unoptimized: true,
    formats: ["image/webp"],
    deviceSizes: [480, 768, 1200, 1920],
    imageSizes: [96, 192, 384],
    minimumCacheTTL: 60 * 60 * 24 * 30,
    qualities: [60, 75],
    remotePatterns: [
      { protocol: "https", hostname: "**" },
    ],
  },
  async headers() {
    return [
      {
        // Pages and API responses are never stored by browsers, CDNs or proxies. Exempt: hashed /_next/static files, resized /_next/image
        // copies, static /images assets, app icons, .well-known manifests and uploaded photos — they can safely be cached (and must be, to load fast and avoid Render 429 bursts)
        source: "/((?!_next/static|_next/image|api/v1/uploads/images|images/|\\.well-known/|icon\\.png|apple-icon\\.png|favicon\\.ico).*)",
        headers: [{ key: "Cache-Control", value: "no-store, no-cache, must-revalidate, max-age=0" }],
      },
      {
        source: "/.well-known/ard.json",
        headers: [
          { key: "Content-Type", value: "application/json; charset=utf-8" },
          { key: "Cache-Control", value: "public, max-age=3600" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      {
        source: "/",
        headers: [{ key: "Link", value: "</.well-known/ard.json>; rel=\"ard\"; type=\"application/json\"" }],
      },
      {
        source: "/images/:path*",
        headers: [{ key: "Cache-Control", value: "public, max-age=31536000, immutable" }],
      },
      {
        source: "/:icon(icon\\.png|apple-icon\\.png|favicon\\.ico)",
        headers: [{ key: "Cache-Control", value: "public, max-age=31536000, immutable" }],
      },
      {
        source: "/:path*",
        headers: [
          { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" },
          { key: "Cross-Origin-Opener-Policy", value: "same-origin-allow-popups" },
          { key: "X-Frame-Options", value: "SAMEORIGIN" },
          { key: "X-Content-Type-Options", value: "nosniff" },
          { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
          { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=(self)" },
        ],
      },
    ];
  },
};

export default nextConfig;

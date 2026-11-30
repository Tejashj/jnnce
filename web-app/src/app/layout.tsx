import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "PharmaLead AI — Manager Command Center",
  description:
    "Dual-track Rx & OTC pharmaceutical lead orchestration, explainable XGBoost/SHAP scoring, and UCPMP 2024 compliance platform.",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" className="dark">
      <body className="min-h-screen bg-[#06090f] text-slate-100 antialiased">
        {children}
      </body>
    </html>
  );
}

// The site's one source of truth: every page's URL, metadata and FAQ.
// Titles stay under 60 characters and descriptions under 160, so search
// results show them whole; web/tests/site.test.mjs enforces both.

// The custom domain lives in the repo's Pages settings (an Actions deploy
// ignores a CNAME file), and vette1123.github.io/najm/* 301s here. Every
// canonical, sitemap and link follows these two lines.
export const SITE_URL = "https://najm.mohamedgado.com";
export const BASE_PATH = "";

export const REPO_URL = "https://github.com/Vette1123/najm";
// The portfolio's own Person node: the same @id there and here makes one entity.
export const PORTFOLIO_URL = "https://www.mohamedgado.com";
export const PROJECT_URL = `${PORTFOLIO_URL}/projects/najm`;
export const OWNER = {
  "@type": "Person",
  "@id": `${PORTFOLIO_URL}/#person`,
  name: "Mohamed Gado",
  alternateName: "محمد جادو",
  url: PORTFOLIO_URL,
  sameAs: [
    "https://www.linkedin.com/in/mgado/",
    "https://github.com/Vette1123",
    "https://x.com/Sadge1996",
    "https://www.facebook.com/mohamedgadodev",
    "https://dev.to/mohamedgado",
    "https://mohamedgado.hashnode.dev",
    "https://medium.com/@boogado66",
  ],
};
export const INDEXNOW_KEY = "6f1d2c7ab3e94d0c8e57a1b46d90c3f2";

const faqEn = [
  [
    "What is Najm?",
    "Najm is a free, open-source terminal emulator for Windows 10 and 11. It is a native Win32 app built on Ghostty's terminal core, with tabs, splits and session restore.",
  ],
  [
    "Is Najm the official Ghostty for Windows?",
    "No. Najm is an independent project built on Ghostty's open-source core through Noctty. It is not affiliated with the Ghostty or Noctty projects. It reads Ghostty's config syntax, so most options and themes work as they are.",
  ],
  [
    "Is Najm free?",
    "Yes. Najm is free and open source under the MIT license, with no account and no paid tier.",
  ],
  [
    "Why does Windows show a SmartScreen warning?",
    "Najm signs its builds with its own certificate, which Windows does not know yet. Click More info, then Run anyway. You can check the download against the published SHA-256 sum first.",
  ],
  [
    "Does Najm collect telemetry?",
    "No. Najm sends no telemetry. Its only network call is the update check against the project's GitHub releases, and you can turn that off.",
  ],
  [
    "Will Najm replace Windows Terminal?",
    "Only if you want it to. Najm installs side by side with Windows Terminal and never touches its settings, so you can try both.",
  ],
];

const faqAr = [
  [
    "ما هو نجم؟",
    "نجم طرفية مجانية مفتوحة المصدر لنظامي ويندوز 10 و11. تطبيق Win32 أصلي مبني على نواة Ghostty، يدعم التبويبات وتقسيم النوافذ واستعادة الجلسة.",
  ],
  [
    "هل يعرض نجم العربية من اليمين إلى اليسار؟",
    "نعم. يعرض نجم العربية من اليمين إلى اليسار في مخرجات الأوامر وعند سطر الأوامر، بحروف موصولة. وفي البرامج التي تملأ الشاشة، مثل vim، تنعكس كل عبارة عربية داخل مكانها. ويأتي نجم بخط عربي أحادي المسافة، فلا تحتاج إلى أي إعداد.",
  ],
  [
    "هل نجم مجاني؟",
    "نعم. نجم مجاني ومفتوح المصدر برخصة MIT، بلا حساب وبلا اشتراك.",
  ],
  [
    "لماذا يظهر تحذير SmartScreen عند التثبيت؟",
    "يوقّع نجم إصداراته بشهادته الخاصة، ولا يعرفها ويندوز بعد. اضغط More info ثم Run anyway. ويمكنك مطابقة الملف مع بصمة SHA-256 المنشورة قبل التشغيل.",
  ],
  [
    "هل يجمع نجم بيانات عن استخدامي؟",
    "لا. لا يرسل نجم أي بيانات استخدام. اتصاله الوحيد بالشبكة هو فحص التحديثات من إصدارات المشروع على GitHub، ويمكنك إيقافه.",
  ],
];

export const pages = [
  {
    slug: "",
    source: "home",
    lang: "en",
    alternate: "ar/",
    nav: "Home",
    title: "Najm: a fast GPU terminal for Windows, built on Ghostty",
    description:
      "Free native terminal for Windows 10 and 11, built on Ghostty's core. Tabs, splits, session restore and image paste, with PowerShell, WSL and Git Bash.",
    updated: "2026-12-27",
    image: "assets/shot-splits-dark.png",
    software: true,
    faq: faqEn,
  },
  {
    slug: "ghostty-for-windows/",
    source: "ghostty-for-windows",
    lang: "en",
    nav: "Ghostty for Windows",
    title: "Ghostty for Windows: native builds you can install today",
    description:
      "Ghostty has no official Windows release yet. Compare the Windows builds you can download and install today: Najm, Noctty and Wintty.",
    updated: "2026-12-27",
    faq: [
      [
        "Is winghostty the same as Noctty?",
        "Yes. winghostty was renamed Noctty in August 2026. Najm is built on Noctty and adds its own fixes and features, such as right-to-left Arabic and Hebrew.",
      ],
      [
        "Does Ghostty run on Windows?",
        "The Ghostty project does not ship an official Windows app at the time of writing. Community projects build its core for Windows; Najm is one of them, packaged as an installer with built-in updates.",
      ],
      [
        "Can I use my Ghostty config in Najm?",
        "Yes, for most of it. Najm reads the same syntax from %LOCALAPPDATA%\\najm\\config.ghostty, so most options and themes work as they are. Options tied to macOS or Linux do not apply.",
      ],
      [
        "Where do I download Ghostty for Windows?",
        "Najm's installer and portable ZIP are on its GitHub releases page. Download the setup .exe for x64, run it, and open Najm from the Start menu.",
      ],
      [
        "Is Najm free?",
        "Yes. Najm is free and open source under the MIT license, like Ghostty and Noctty.",
      ],
      [
        "Does it work with WSL, PowerShell and Git Bash?",
        "Yes. Najm finds PowerShell 7, Windows PowerShell, cmd, Git Bash and every WSL distro on its own, and opens each in a tab or split.",
      ],
      [
        "Why does Windows warn me when I run the installer?",
        "Najm signs its builds with its own certificate, which SmartScreen does not know yet. Click More info, then Run anyway. You can check the file first against SHA256SUMS-windows-x64.txt in the same release.",
      ],
      [
        "Does it work over Remote Desktop?",
        "Yes. Where OpenGL 4.3 is not available, as in Remote Desktop or a VM without 3D acceleration, Najm uses its Direct3D 11 renderer, which is in beta.",
      ],
    ],
  },
  {
    slug: "windows-terminal-alternative/",
    source: "windows-terminal-alternative",
    lang: "en",
    nav: "Windows Terminal alternative",
    title: "A Windows Terminal alternative built on Ghostty | Najm",
    description:
      "Thinking of leaving Windows Terminal? Najm installs beside it and adds Ghostty's core and config. See what differs and how each setting translates.",
    updated: "2026-12-27",
    faq: [
      [
        "Can I run Najm and Windows Terminal together?",
        "Yes. They install side by side. Najm does not read or change Windows Terminal's settings.json, and does not change your default terminal.",
      ],
      [
        "Can Najm import my Windows Terminal settings?",
        "No, there is no importer. The two use different config models, so copy the lines you need using the table on this page.",
      ],
      [
        "Does Najm have quake mode?",
        "Yes, it is called the quick terminal. Bind toggle_quick_terminal to a key with the global: prefix, and it drops down over whatever app is in front while Najm is running.",
      ],
    ],
  },
  {
    slug: "ghostty-config-windows/",
    source: "ghostty-config-windows",
    lang: "en",
    nav: "Ghostty config on Windows",
    title: "Ghostty config on Windows: file, themes, keybinds | Najm",
    description:
      "Where the Ghostty config file lives on Windows, lines to start from, light and dark themes, a quake terminal, and the options that do nothing here.",
    updated: "2026-12-27",
    faq: [
      [
        "Where is the Ghostty config file on Windows?",
        "Ghostty has no Windows release of its own. Najm keeps its config at %LOCALAPPDATA%\\najm\\config.ghostty, and Noctty at %LOCALAPPDATA%\\noctty\\config.ghostty. Both use Ghostty's syntax.",
      ],
      [
        "Can I use the same Ghostty config on Mac and Windows?",
        "Yes. Keep the shared lines in one file, and put lines for one system in a second file that the first names with config-file = ?name. The question mark skips the file on machines that do not have it.",
      ],
      [
        "How do I change the theme in Najm?",
        "Add theme = and a name to the config file, then press Ctrl+Shift+, to reload. The command najm +list-themes shows every bundled theme, and the Settings window has the same list in a dropdown.",
      ],
    ],
  },
  {
    slug: "arabic-terminal-windows/",
    source: "arabic-terminal-windows",
    lang: "en",
    nav: "Arabic text",
    title: "Arabic in a Windows terminal: right to left, fonts | Najm",
    description:
      "Najm shows Arabic and Hebrew right to left on Windows, letters joined, in a built-in monospace font. See how it works and where the limits are.",
    updated: "2026-12-27",
    faq: [
      [
        "Does Windows Terminal support right-to-left Arabic?",
        "Not at the time of writing. It draws Arabic from left to right, and the request for right-to-left text is still open on its GitHub. Najm runs the same shells and shows Arabic from the right.",
      ],
      [
        "Does Najm display Arabic right to left?",
        "Yes, in command output and at the prompt, with joined letters. In full-screen apps such as vim, each Arabic phrase turns round inside the columns the app gave it.",
      ],
      [
        "Why does Arabic look uneven in my terminal?",
        "Most terminal fonts have no Arabic, so Windows draws it in a proportional font that sits unevenly in the cell grid. Najm has a monospace Arabic font built in, so its Arabic lines up without setup.",
      ],
      [
        "Which font should I use for Arabic?",
        "None, in Najm: it has one built in, made from Cascadia Code. In another terminal, install the current Cascadia Code release from Microsoft's GitHub. The copy that ships with Windows has no Arabic.",
      ],
    ],
  },
  {
    slug: "paste-images-claude-code-windows/",
    source: "paste-images",
    lang: "en",
    nav: "Paste images in Claude Code",
    title: "Paste screenshots into Claude Code on Windows | Najm",
    description:
      "Press Ctrl+V to attach a screenshot in Claude Code or opencode on Windows. What to do when only a file name is pasted, or nothing at all.",
    updated: "2026-12-27",
    faq: [
      [
        "Which key pastes an image into Claude Code on Windows?",
        "In Najm, Ctrl+V. Claude Code also has its own key, Alt+V, on Windows and in WSL.",
      ],
      [
        "Why can't I paste an image into a terminal app on Windows?",
        "A terminal only sends text. An image-aware app has to be told a paste happened so it can read the clipboard itself. Najm sends an empty bracketed paste for that, the way Windows Terminal does.",
      ],
      [
        "Why does Claude Code get only a file name, not the picture?",
        "The clipboard holds a file, not a picture. An image copied in Explorer pastes as its path. Capture it with Win+Shift+S, or open it and copy the image itself, then press Ctrl+V.",
      ],
    ],
  },
  {
    slug: "download/",
    source: "download",
    lang: "en",
    nav: "Download",
    title: "Download Najm for Windows: installer and portable ZIP",
    description:
      "Download Najm for Windows 10 and 11 on x64 as an installer or portable ZIP. How to get past SmartScreen and check the file's SHA-256 before you run it.",
    updated: "2026-10-31",
    software: true,
  },
  {
    slug: "ar/",
    source: "ar",
    lang: "ar",
    alternate: "",
    nav: "الرئيسية",
    title: "نجم: طرفية سريعة لويندوز مبنية على Ghostty",
    description:
      "نجم طرفية مجانية لويندوز 10 و11 تعرض العربية من اليمين إلى اليسار بحروف موصولة، مبنية على نواة Ghostty، مع التبويبات وتقسيم النوافذ واستعادة الجلسة.",
    updated: "2026-12-27",
    image: "assets/shot-splits-dark.png",
    software: true,
    faq: faqAr,
  },
];

export const ui = {
  en: {
    dir: "ltr",
    locale: "en_US",
    skip: "Skip to content",
    download: "Download",
    github: "GitHub",
    menu: [
      ["ghostty-for-windows/", "Ghostty for Windows"],
      ["windows-terminal-alternative/", "Compare"],
      ["ghostty-config-windows/", "Config"],
      ["arabic-terminal-windows/", "Arabic"],
      ["ar/", "العربية"],
    ],
    faqTitle: "Questions",
    closeTitle: "Try Najm on your machine",
    closeText: "Free and open source. It installs beside your current terminal.",
    relatedTitle: "More about Najm",
    home: "Home",
    footer:
      "Najm is an independent project, not affiliated with the Ghostty or Noctty projects. MIT license.",
    madeBy: "Made by",
    analyticsNote:
      "Visits to this site are counted, without cookies, by PostHog analytics on EU servers. The Najm app sends nothing.",
    copy: "Copy",
    copied: "Copied",
    logoAlt: "Najm home",
    socialAlt: "The Najm star mark and the line: a fast GPU terminal for Windows.",
  },
  ar: {
    dir: "rtl",
    locale: "ar_AR",
    skip: "انتقل إلى المحتوى",
    download: "تنزيل",
    github: "GitHub",
    menu: [
      ["arabic-terminal-windows/", "دليل العربية"],
      ["ar/#install", "التثبيت"],
      ["", "English"],
    ],
    faqTitle: "أسئلة شائعة",
    closeTitle: "جرّب نجم على جهازك",
    closeText: "مجاني ومفتوح المصدر، ويعمل إلى جانب طرفيتك الحالية.",
    relatedTitle: "المزيد عن نجم",
    home: "الرئيسية",
    footer: "نجم مشروع مستقل، ولا يتبع مشروعي Ghostty أو Noctty. رخصة MIT.",
    madeBy: "من تطوير",
    analyticsNote: "تُعدّ زيارات هذا الموقع بلا كوكيز عبر تحليلات PostHog على خوادم في الاتحاد الأوروبي. أما تطبيق نجم فلا يرسل شيئًا.",
    copy: "نسخ",
    copied: "تم النسخ",
    logoAlt: "الصفحة الرئيسية لنجم",
    socialAlt: "شعار نجم على شكل نجمة، مع العبارة: طرفية سريعة لويندوز.",
  },
};

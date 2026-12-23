<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
  <img src="assets/logo-light.svg" width="96" height="96" alt="iz.nvim logosu">
</picture>

# iz.nvim

[English](README.md) | **Türkçe**

AI agent'ının yazdığı kodu Neovim'den çıkmadan incele, satır satır yorum gönder ve iş bitene kadar cevaplarını kontrol et.

[![iz.nvim demosu: bir dosyayı stage'le, bir satıra yorum yaz, agent'ın cevabını kontrol et, yorumu çözülmüş say ve Session'ı kapat](demo/iz-demo.gif)](demo/iz-demo.mp4)

*Yaklaşık bir dakikada bir inceleme döngüsü. Tam çözünürlüklü videoyu indirmek için tıkla.*

```
:Iz  →  incele, stage'le, yorum yaz  →  Claude Code'da /iz  →  agent düzeltir ve cevaplar  →  :Iz  →  … → :IzDone
```

- **Stage'lemek onay demek.** Beğendiğin Hunk'ı stage'le. Bir sonraki turda sadece henüz onaylamadıkların görünür; agent'ın onaylı kodun üstüne yaptığı değişiklikler de buna dahil.
- **Yorumlar satırıyla birlikte gider.** Agent, ilgilenmesi gereken her yorum için `dosya:satır` içeren kısa bir Brief (`.iz/brief.md`) alır, belirsiz bir paragraf değil.
- **Agent iddia eder, sen karar verirsin.** Agent `addressed`, `declined`, `question` ya da `answered` diye cevaplar; bir yorumu çözülmüş saymak yalnızca sana kalır.
- **Her görev için bir Session.** Her Session açıldığı andaki bir anlık görüntüyle karşılaştırılır, böylece önceki görevin commit'lenmemiş işi araya karışmaz.

MCP sunucusu ya da arka planda çalışan bir süreç yok: Neovim ve agent yalnızca `.iz/` içindeki dosyalar üzerinden konuşur.

## Gereksinimler

- Neovim 0.10+ (karakter düzeyinde diff vurgusu için 0.12 önerilir)
- git
- İsteğe bağlı: yorumlara ekran görüntüsü yapıştırmak için `pngpaste` (macOS), `wl-paste` ya da `xclip` (Linux)

## Kurulum

[lazy.nvim](https://github.com/folke/lazy.nvim) ile:

```lua
{
  "akythedev/iz.nvim",
  version = "*", -- son sürüm; main'i takip etmek için kaldır
  cmd = { "Iz", "IzDone", "IzExport", "IzInstallClaude" },
  opts = {},
}
```

Ardından bir kez:

```vim
:IzInstallClaude
```

Bu komut `/iz`, `/iz-coreview` ve `/iz-summary` skill'lerini `~/.claude/skills/` altına yazar ve `~/.claude/settings.json` dosyasına bir Stop hook'u ekler; böylece iz, agent'ın turunu ne zaman bitirdiğini bilir. Hook, `.iz/` olmayan projelerde hiçbir şey yapmaz. `settings.json`'ın yanına bir yedek yazılır ve `:IzInstallClaude!` ikisini de geri kaldırır. Kurulumu `:checkhealth iz` ile kontrol edebilirsin.

## Döngü

1. Agent'a bir görev ver.
2. `:Iz` çalışma alanını açar: solda dosyalar, ortanın solunda Base, ortanın sağında çalışma ağacı, yorum varsa en sağda yorum paneli.
3. Onayladığını stage'le, onaylamadığına yorum yaz.
4. Claude Code'da `/iz` çalıştır. Brief'i okur, kodu düzeltir ve cevaplarını `.iz/inbox/` altına yazar.
5. iz cevapları ve değişiklikleri alır. Filtreyle (`<leader>if` / `f`) sadece henüz onaylamadıklarını görürsün.
6. Düzeltmesini kontrol ettiğin yorumları çözülmüş say ya da cevap yazıp geri gönder.
7. Görev bitince `:IzDone`, ardından bir sonrakine `:Iz` ile başla.

Düzeltmeyi aramadan kontrol etmek için thread'i aç (panelde `<CR>`, diff'te `<leader>ik`): iz, mesajların altında son mesajından beri yorum yazdığın satırlarda neyin değiştiğini gösterir.

```
you
Handle the error here

agent · addressed
Returns early when the file can't be read

changed since your message
-local data = read(path)
+local data, err = read(path)
+if not data then return nil, err end
```

Agent `addressed` dediği halde o satırlar aynıysa thread bunu söyler. Başka dosyalardaki değişiklikler burada görünmez; onları agent'ın notu anlatmalı.

Kodun neden böyle olduğundan emin değil misin? `<leader>ia` ile sor: yorum agent'a "answer only" işaretiyle gider, agent koda dokunmadan thread'de `answered` diyerek açıklar. Ardından yazacağın normal bir cevap soruyu işe çevirir. Soru sormak güncel `/iz` skill'ini gerektirir, bu yüzden 2.x'ten güncelledikten sonra `:IzInstallClaude` komutunu yeniden çalıştır.

Başka bir agent mı kullanıyorsun? `:IzExport`, inbox talimatlarıyla birlikte Brief'i panoya kopyalar. Dosya yazabilen her agent cevap verebilir.

## Co-reviewer

Büyük işlerde ilk bakışı ikinci bir agent'a bırak. Agent işini bitirince Claude Code'da `/iz-coreview` çalıştır: co-reviewer temiz bir context'te başlar, commit'lenmemiş değişiklikleri okur ve bulgularını `.iz/coreview/` altına yazar. Koda dokunmaz, agent'la konuşmaz.

Komuttan sonra kendi review skill'ini ya da neye odaklanacağını yazarsan co-reviewer varsayılanı (hatalar, eksik durumlar ve riskler; stil yok) yerine onu izler:

```
/iz-coreview code-review
/iz-coreview check error handling in the new endpoints
```

`:Iz`'i aç: bulgular panelde "Suggested by the co-reviewer" başlığı altında ve diff'te satır içinde durur. Sen karar verene kadar hiçbiri agent'a gitmez:

- `s` öneriyi olduğu gibi gönderir (thread'e "sent to the agent" düşer).
- `a` kendi notunla gönderir.
- `i` yok sayar; `I` göndermediğin bütün önerileri yok sayar.

Kendi yorumlarını da ekle, sonra her zamanki gibi `/iz` çalıştır: agent gönderdiğin her şeyi tek Brief'te alır, her thread'de co-reviewer, sen ve agent bir arada görünür.

## Özetler

Diff neyin değiştiğini gösterir; nedenini sadece agent bilir. Büyük bir işten sonra aynı Claude Code konuşmasında `/iz-summary` çalıştır: agent en az 20 satırı değişen her dosya için bir ile üç cümlelik bir özeti `.iz/summaries/` altına yazar (`/iz-summary 50` eşiği yükseltir).

`:Iz`'de özeti olan dosyanın diff'inin iki tarafının üstünde "agent says" etiketli bir şerit çıkar. Bu agent'ın iddiasıdır, hüküm değil: kodu yine de oku. Özetten sonra dosya değişirse şerit "outdated" der. Özeti olmayan dosyada şerit çıkmaz. Hiç göstermemek için `summary_height = 0`.

## Worktree'ler

Agent'ları paralel, her birini kendi [git worktree](https://git-scm.com/docs/git-worktree)'sinde mi çalıştırıyorsun? Hepsini tek Neovim'den review et. Dosya listesinde `w`, diff'te `<leader>iw` ya da `:Iz worktrees` deponun bütün worktree'lerini listeler, seni bekleyenler en üstte:

```
   feat/login  6 files  +120 -14  2 replies · 4 hunks left
   fix/anchor  2 files  +18 -3    2 hunks left · agent finished
 ● main        3 files  +42 -8    ✓ all staged
   feat/send   9 files            no session
```

`<CR>` review'u oraya taşır: dosyalar, diff ve yorumlar o worktree'nindir. Sekmenin klasörü de değişir, böylece dosya seçiciler ve grep doğru kodda arar. Her worktree'nin kendi Session'ı vardır, gidip gelmek hiçbir şeyi kaybettirmez. Session'ı olmayan birini seçmek yeni bir Session başlatır.

Bakmadığın bir worktree'de agent işini bitirince iz hangisi olduğunu söyler. Bu, iz'de en az bir kez açtığın worktree'lerde çalışır.

## Tuşlar

| Nerede | Tuş | İşlem |
| --- | --- | --- |
| Dosya listesi | `<CR>` | dosyayı diff'te aç ve ilk hunk'ına git |
| | `s` / `u` / `x` | dosyayı stage'le / unstage'le / değişiklikleri at |
| | `U` | son atmayı geri al |
| | `c` | dosyaya yorum yaz |
| | `f` | "sadece unstaged" filtresini aç/kapat |
| | `p` | yorum paneline git (panelin içindeyken: kapat) |
| | `w` | başka bir worktree'yi review et |
| | `R` / `q` | yenile / kapat |
| Her yerde | `?` (diff'te: `<leader>i?`) | bu penceredeki tuşları listele |
| Diff | `<leader>in` | seni bekleyen sıradaki işe git |
| | `<leader>iS` | hunk'ı stage'le ve seni bekleyen sıradaki işe geç |
| | `]h` / `[h` | sonraki / önceki hunk (sonraki dosyaya geçer) |
| | `<leader>is` / `iu` / `ix` | hunk'ı stage'le / unstage'le / at (visual: aralıktaki tüm hunk'lar) |
| | `<leader>iU` | son atmayı geri al |
| | `<leader>ic` | satıra yorum yaz (visual: aralığa) |
| | `<leader>iC` | hunk'a yorum yaz |
| | `<leader>ia` | satır (visual: aralık) hakkında soru sor; agent kodu değiştirmeden cevaplar |
| | `<leader>ik` | bu satırdaki yorumun thread'ini oku |
| | `<leader>il` | dosya listesine dön |
| | `<leader>if` / `ip` / `iq` | filtre / panele git / kapat |
| | `<leader>iw` | başka bir worktree'yi review et |
| Panel | `<CR>` | thread'i (konuşmanın tamamı) aç ve kodunu göster |
| | `a` | cevap yaz |
| | `r` / `i` / `o` | çözüldü / yok say / yeniden aç |
| | `s` | co-reviewer önerisini agent'a olduğu gibi gönder |
| | `I` | gönderilmemiş bütün co-reviewer önerilerini yok say |
| | `m` | yorumu diff'teki imlecin olduğu satıra taşı |
| Thread | `a` / `r` / `i` / `o` | cevap yaz / çözüldü / yok say / yeniden aç |
| | `s` | gönder (co-reviewer önerileri) |
| | `q` / `<Esc>` | kapat |
| Worktree'ler | `<CR>` / `R` / `q` | review et / yenile / kapat |
| Yorum editörü | `<C-s>` ya da `:w` | kaydet |
| | `q` | vazgeç |
| | `<C-t>` + numara | `templates` içinden hazır bir yorum ekle |
| | `<C-v>` (insert) | ekran görüntüsü yapıştır (görüntü yoksa normal `<C-v>`) |

Dosya listesinin başlığı ilerlemeyi gösterir: stage'lenen hunk sayısı / toplam ve açık yorumlar. Listede imleçle gezinirken her dosya diff'te görünür, sen listede kalırsın; `<CR>` dosyanın içine geçer. Kapatmak için `preview_on_move = false`.

Diff penceresindeki tuşlar `<leader>i` ile başlar, çünkü sağ taraf senin gerçek dosyandır ve düzenlenebilir kalır. Kendi düzenlemelerin de agent'ınkiler gibi Unstaged olarak görünür. `<leader>in`, `if`, `ip`, `il`, `iw` ve `iq` dosya listesinde ve panelde de çalışır.

Review'un çoğu için iki tuş yeter. `<leader>in` seni bekleyen sıradaki işe götürür: önce agent'ın cevapları, sonra co-reviewer önerileri, sonra onaylamadığın hunk'lar. `<leader>iS` hunk'ı stage'ler ve ilerler. Yorum yazdığın hunk'lar agent cevap verene kadar atlanır; geçtiğin işler sonra yeniden karşına çıkar. `<leader>in` thread içinde de çalışır.

Review sırasında kod okumak: diff penceresinden `gd`, `:edit` ya da bir dosya seçici, dosyayı review'un hemen yanındaki bir okuma sekmesinde, imleç hedefteyken açar. Diff olduğu gibi kalır; `gT` ya da `:Iz` seni geri götürür. Sonraki atlamalar aynı okuma sekmesini kullanır.

## Komutlar

| Komut | |
| --- | --- |
| `:Iz` | çalışma alanını açar, aktif Session yoksa yenisini başlatır |
| `:Iz comment` | Session'ın tamamına yorum yazar (ekran görüntüsü eklenebilir) |
| `:Iz worktrees` | deponun worktree'lerini listeler, seçtiğini review'a açar |
| `:Iz history` | geçmiş Session'ları ve thread'lerini gösterir |
| `:IzDone` | Session'ı kapatır; açık yorumlar onayından sonra yok sayılır |
| `:IzExport` | Brief'i herhangi bir agent için kopyalar |
| `:IzInstallClaude[!]` | Claude Code skill'lerini ve hook'unu kurar (ya da kaldırır) |

## Ayarlar

Varsayılanlar, hepsi isteğe bağlı:

```lua
require("iz").setup({
  files_width = 42,
  panel_width = 56,
  summary_height = 5, -- diff'in üstündeki agent özetinin satır sayısı; 0 gizler
  preview_on_move = true, -- diff, dosya listesindeki imleci takip eder
  thread = { width = 0.6, height = 0.6 }, -- thread penceresi, ekranın oranı olarak
  editor = { width = 0.6, height = 0.3 }, -- yorum editörü: genişlik ve yazma alanının yüksekliği
  templates = {}, -- sık yazdığın yorumlar, örneğin { "Bunun için test ekle", "Basitleştir" }
  keymaps = {
    paste_image = "<C-v>",
    template = "<C-t>", -- ardından hazır yorumun numarası
    files = { open = "<CR>", stage = "s", unstage = "u", discard = "x", undo_discard = "U",
              toggle_filter = "f", comment = "c", toggle_panel = "p", refresh = "R",
              worktrees = "w", close = "q", help = "?" },
    diff = { stage = "<leader>is", unstage = "<leader>iu", discard = "<leader>ix",
             undo_discard = "<leader>iU", toggle_filter = "<leader>if", comment = "<leader>ic",
             comment_hunk = "<leader>iC", ask = "<leader>ia", open_thread = "<leader>ik",
             next_waiting = "<leader>in", stage_next = "<leader>iS",
             toggle_panel = "<leader>ip", focus_files = "<leader>il",
             next_hunk = "]h", prev_hunk = "[h", worktrees = "<leader>iw",
             close = "<leader>iq", help = "<leader>i?" },
    panel = { jump = "<CR>", reply = "a", resolve = "r", ignore = "i", reopen = "o",
              send = "s", ignore_suggestions = "I", move = "m", close = "q", help = "?" },
    worktrees = { open = "<CR>", refresh = "R", close = "q" },
  },
})
```

Yorum editörü, neye yorum yazdığını (kodu ya da cevap verdiğin thread'i) yazma alanının üstünde gösterir. Buffer'ın kendi dosya türü vardır, `iz-comment`; markdown olarak renklendirilir, böylece tamamlama eklentileri ve dil sunucuları ona karışmaz. Bu sadece o buffer'ı etkiler.

Sürekli yazdığın yorumları `templates` listesine koy: editör ilk dokuzunu yazma alanının altında listeler, `<C-t>` ve ardından bir numara seçtiğini ekler. İstersen düzenler, istersen doğrudan kaydedersin.

Bir tuşu kapatmak için `""` ver. Vurgu grupları (`IzStaged`, `IzNewSinceApproval`, `IzComment`, `IzClaim`, `IzFloat`, `IzFloatBorder`, …) `default = true` ile tanımlıdır, yani renk temaların bunları ezebilir.

## Dosyalar

`.iz/` deponun kökünde durur ve `.git/info/exclude` dosyasına eklenir; `.gitignore` dosyana hiç dokunulmaz.

```
.iz/
├── brief.md        agent'ın okuduğu dosya (Neovim yazar)
├── inbox/          agent cevapları, her Brief için bir dosya (agent yazar)
├── coreview/       co-reviewer önerileri (co-reviewer yazar)
├── summaries/      dosya özetleri (agent yazar)
├── current         aktif Session'ın id'si
└── sessions/<id>/  session.json, atılan hunk'lar (trash/), ekran görüntüleri (assets/),
                    yorum yazılan dosyaların o anki hali (snapshots/)
```

## Geliştirme

```sh
make test
```

Alan dili [CONTEXT.md](CONTEXT.md) dosyasında, katkı verenler ve agent'lar için kurallar [AGENTS.md](AGENTS.md) dosyasında (ikisi de İngilizce).

## Logo

z, Neovim'in N'sinin yan yatmış hâli; sıfırdan çizildi ve renkleri değiştirildi. [Neovim](https://neovim.io) logosu Jason Long'a ait, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). iz.nvim'in Neovim projesiyle resmî bir bağı yok.

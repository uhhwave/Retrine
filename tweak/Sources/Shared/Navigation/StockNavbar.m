#import "StockNavbar.h"

static NSDictionary<NSString *, NSString *> *sg_stockURIs;

NSDictionary<NSString *, NSString *> *SGRNavbarStockURIs(void) {
    return sg_stockURIs ?: @{};
}

void SGSetStockNavbarURIs(NSDictionary<NSString *, NSString *> *urisByTitle, void (*refresh)(void)) {
    NSDictionary *uris = [urisByTitle copy] ?: @{};
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGSetStockNavbarURIs(uris, refresh); });
        return;
    }
    if ([uris isEqualToDictionary:SGRNavbarStockURIs()]) return;
    sg_stockURIs = uris;
    refresh();
}

static NSString *uniqueStockID(NSString *page, id<NSFastEnumeration> ids, SGStockPageLookup lookup) {
    NSString *match = nil;
    for (NSString *ident in ids) {
        if (!SGRNavbarSamePage(page, lookup(ident))) continue;
        if (match) return nil;
        match = ident;
    }
    return match;
}

NSDictionary *SGStockNavbarAliases(id<NSFastEnumeration> missing, id<NSFastEnumeration> available, SGStockPageLookup lookup) {
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    for (NSString *ident in missing) {
        NSString *page = lookup(ident);
        if (!page || ![uniqueStockID(page, missing, lookup) isEqual:ident]) continue;
        NSString *current = uniqueStockID(page, available, lookup);
        if (current) aliases[ident] = current;
    }
    return aliases;
}

// The page each label Spotify 9.1.90-9.2.2 puts under one of its own tabs opens, in every language it has
// (SPTStrings.bundle: NavigationUI_TabBarItemsImpl sNavTitleHome, sNavTitleSearch, sNavTitleCollection and
// CreateMenu_TabBarItemImpl sNavTitleCreate). A saved tab of Spotify's is named by its label then, which outlives a
// change of Spotify's language: nothing on the bar is named so any more.
NSString *SGStockNavbarPage(NSString *title) {
    if (!title) return nil;
    NSString *live = sg_stockURIs[title];
    if (live) return live;
    static NSDictionary<NSString *, NSString *> *pages;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary<NSString *, NSArray<NSString *> *> *titles = @{
            @"spotify:home": @[
                @"Acasă", @"Accueil", @"Ana Sayfa", @"Avaleht", @"Domov", @"Domů", @"Hasiera", @"Heim", @"Hem", @"Hjem",
                @"Home", @"Ikhaya", @"Inici", @"Inicio", @"Início", @"Kezdőlap", @"Koti", @"Mwanzo", @"Pagrindinis",
                @"Početna", @"Početna stranica", @"Start", @"Sākums", @"Trang chủ", @"Tuis", @"Utama", @"Əsas səhifə",
                @"Αρχική", @"Главная", @"Головна", @"Начало", @"Почеток", @"מסך הבית", @"الصفحة الرئيسية", @"صفحه اصلی",
                @"ہوم", @"मुख्य पृष्ठ", @"होम", @"হোম", @"ਹੋਮ", @"હોમ", @"ହୋମ୍", @"முகப்பு", @"హోమ్", @"ಹೋಮ್", @"ഹോം",
                @"หน้าหลัก", @"መነሻ ገጽ", @"ホーム", @"主页", @"首頁", @"홈"
            ],
            @"spotify:search": @[
                @"Arama", @"Axtarış", @"Bilaketa", @"Buscar", @"Cari", @"Caută", @"Cerca", @"Haku", @"Hledání",
                @"Hľadanie", @"Iskanje", @"Keresés", @"Leit", @"Maghanap", @"Meklēšana", @"Otsing", @"Paieška",
                @"Pretražite", @"Procurar", @"Recherche", @"Ricerca", @"Search", @"Sesha", @"Soek", @"Suche", @"Sök",
                @"Søg", @"Søk", @"Tafuta", @"Tražilica", @"Tìm kiếm", @"Wyszukiwanie", @"Zoeken", @"Αναζήτηση",
                @"Поиск", @"Пошук", @"Пребарување", @"Търсете", @"חיפוש", @"ابحث", @"بحث", @"تلاش کرو", @"تلاش کریں",
                @"جستجو", @"قلّب", @"खोजीं", @"खोजें", @"खोज्नुहोस्", @"शोधा", @"অনুসন্ধান করুন", @"ਖੋਜੋ", @"શોધો",
                @"ସର୍ଚ୍ଚ କରନ୍ତୁ", @"தேடு", @"వెతకండి", @"ಹುಡುಕಿ", @"തിരയുക", @"ค้นหา", @"ፈልግ", @"搜尋", @"搜索", @"検索",
                @"검색하기"
            ],
            @"spotify:collection": @[
                @"A tua Biblioteca", @"A túa mediateca", @"Biblioteca ta", @"Biblioteka", @"Bibliotheek", @"Bibliothek",
                @"Bibliothèque", @"Dit bibliotek", @"Ditt bibliotek", @"Gyűjteményem", @"Jou biblioteek", @"Kitabxanan",
                @"Kitaplığın", @"Koleksi Kamu", @"La teva biblioteca", @"La tua libreria", @"Library Mo",
                @"Liburutegia", @"Maktaba Yako", @"Mana bibliotēka", @"Mano biblioteka", @"Moja zbirka",
                @"Oma kirjasto", @"Pustaka Anda", @"Safnið þitt", @"Sinu teek", @"Sua Biblioteca", @"Thư viện",
                @"Tu biblioteca", @"Tvoja knižnica", @"Tvoje knihovna", @"Umtapo Wakho", @"Vaša biblioteka",
                @"Your Library", @"Βιβλιοθήκη", @"Вашата библиотека", @"Моя бібліотека", @"Моя медиатека",
                @"Твојата збирка", @"הספרייה", @"آپ کی لائبریری", @"تہاڈی لائبریری", @"مكتبتك", @"مكتبتك الموسيقية",
                @"کتابخانه شما", @"आपकी लाइब्रेरी", @"आपन भंडार", @"तपाईंको लाइब्रेरी", @"तुमची लायब्ररी",
                @"আপনার লাইব্রেরি", @"ਤੁਹਾਡੀ ਲਾਇਬ੍ਰੇਰੀ", @"તમારી લાઇબ્રેરી", @"ଆପଣଙ୍କର ଲାଇବ୍ରେରୀ", @"உங்கள் லைப்ரரி",
                @"మీ లైబ్రరీ", @"ನಿಮ್ಮ ಲೈಬ್ರರಿ", @"നിങ്ങളുടെ ലൈബ്രറി", @"คอลเลกชันของคุณ", @"የእርስዎ ማከማቻ", @"マイライブラリ",
                @"你的音樂庫", @"音乐库", @"내 라이브러리"
            ],
            @"spotify:create-menu": @[
                @"Buat", @"Búa til", @"Crea", @"Crear", @"Create", @"Creează", @"Criar", @"Créer", @"Erstellen",
                @"Gumawa", @"Izradi", @"Izveidot", @"Kreirajte", @"Kurti", @"Lag", @"Loo", @"Luo", @"Létrehozás",
                @"Maak", @"Maken", @"Napravite", @"Oluştur", @"Opret", @"Skapa", @"Sortu", @"Tạo", @"Unda", @"Ustvari",
                @"Utwórz", @"Vytvoriť", @"Vytvořit", @"Yarat", @"Yenza", @"Δημιουργία", @"Создать", @"Создај",
                @"Створити", @"Създайте", @"יצירה", @"إنشاء", @"ایجاد کردن", @"بناؤ", @"بنائیں", @"دير", @"तयार करा",
                @"बनाईं", @"बनाएँ", @"सिर्जना गर्नुहोस्", @"তৈরি করুন", @"ਬਣਾਓ", @"બનાવો", @"ତିଆରି କରନ୍ତୁ",
                @"உருவாக்கு", @"రూపొందించండి", @"ರಚಿಸಿ", @"സൃഷ്ടിക്കുക", @"สร้าง", @"ፍጠር", @"创建", @"制作する", @"建立",
                @"만들기"
            ],
        };
        NSMutableDictionary<NSString *, NSString *> *byTitle = [NSMutableDictionary dictionary];
        [titles enumerateKeysAndObjectsUsingBlock:^(NSString *uri, NSArray<NSString *> *names, BOOL *stop) {
            for (NSString *name in names) byTitle[name] = uri;
        }];
        pages = byTitle;
    });
    return pages[title];
}

// Search's page is spotify:find on 9.1.90 and spotify:search on 9.2.0. 9.1.90 opens Create as the playlist creation
// container; spotify:create-menu is the same page by the name the router also takes.
NSDictionary<NSString *, NSString *> *SGRNavbarPageSymbols(void) {
    return @{
        @"spotify:home": @"house",
        @"spotify:find": @"magnifyingglass",
        @"spotify:search": @"magnifyingglass",
        @"spotify:collection": @"books.vertical",
        @"spotify:internal:playlist-creation-container": @"plus",
        @"spotify:create-menu": @"plus",
    };
}

BOOL SGRNavbarSamePage(NSString *uri, NSString *other) {
    if (!uri || !other) return NO;
    if ([uri isEqualToString:other]) return YES;
    NSString *symbol = SGRNavbarPageSymbols()[uri];
    return symbol && [symbol isEqualToString:SGRNavbarPageSymbols()[other]];
}

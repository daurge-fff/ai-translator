import Foundation

/// Legal copy, written out in full for each language.
///
/// These are the documents the app links to from Profile and from the sign-in
/// screen. They describe what the service actually does — which fields leave the
/// device, how long they are kept, where they are processed, and what rights the
/// person has — because a policy that contradicts the code is worse than none.
enum Legal {
    /// The person responsible for the data, and the only address to write to.
    static let controller = """
    German Vitiaz, self-employed software developer and educator.
    Taxpayer identification number (INN): 744705116542.
    Email: daurge@duck.com
    A postal address for legal notices is available on request.
    """

    /// Shown at the top of both documents, so a stale copy is obvious.
    static let lastUpdated = "8 December 2026"

    /// The privacy policy in a language code.
    static func privacy(_ code: String) -> String {
        code.lowercased().hasPrefix("ru") ? ruPrivacy : enPrivacy
    }

    /// The terms of service in a language code.
    static func terms(_ code: String) -> String {
        code.lowercased().hasPrefix("ru") ? ruTerms : enTerms
    }

    // MARK: - English

    static let enPrivacy = """
    Privacy Policy
    Last updated: \(lastUpdated)

    Controller
    \(controller)

    Slowglot is a translation app. This policy explains what it collects, why,
    for how long, and what you can do about it. It is written with the EU and UK
    GDPR in mind, and with comparable laws elsewhere. Where a mandatory local law
    gives you stronger rights, that law applies.

    What you type is sent for translation

    To translate, the app sends your text, the source and target language, the
    regional variant and the situation you described to the translation server.
    The server forwards the text to the model provider and returns the
    translation. This is the only way a translation can happen, so it cannot be
    turned off while translation is in use.

    What is stored

    Account: the email address and display name from your Google account, and
    the profile picture URL if you have one. We never see your Google password.

    Identifiers: a random device identifier generated on first launch, kept in
    the system keychain. It is used to apply a block to a device rather than an
    account, and to deliver notifications addressed to this installation.

    Translation history: the source text, the translation, the language pair,
    the situation and the time. History is stored on your device and, once you
    are signed in, on the server so it follows you to another phone.

    Situations: the templates you write, stored the same way.

    Preferences: theme, accent colour and behaviour toggles. These stay on the
    device.

    Technical data: IP address, device model and operating system in server logs,
    for security, rate limiting and debugging.

    Diagnostics: if you have agreed to share analytics with the developer in iOS
    settings, crash and usage events are collected. They are not linked to your
    translation content.

    Why it is processed

    Providing the translation — performance of the service you asked for.
    Keeping your account and history — performance of the service.
    Security, abuse prevention, rate limiting and bans — legitimate interest.
    Diagnosing crashes and improving the app — consent, withdrawable at any time
    in iOS Settings → Privacy & Security → Analytics.

    How long it is kept

    History and situations: until you delete them. Deleting a translation in the
    app deletes it on the server as well. Deleting your account deletes all of it.

    Account record: until you delete your account.
    Server logs: 30 days.
    Block records: until the block expires or is lifted.

    Who else is involved

    Google processes sign-in. The model provider processes the text you ask to
    translate. Both act on documented instructions and are bound by their own
    terms. We do not sell data, do not build advertising profiles, and do not use
    your text to train models.

    Where it is processed

    Data is processed in the European Union and, for the model provider, in the
    United States. Transfers rely on the European Commission's Standard
    Contractual Clauses or an equivalent safeguard.

    Your rights

    You can ask for a copy of your data, correct it, delete it, restrict or
    object to processing, and receive it in a portable format. Most of it you can
    do yourself in the app. For the rest, write to daurge@duck.com and you will
    receive an answer within 30 days. You may also complain to a supervisory
    authority, for example the one in your country of residence.

    Children

    The app is not directed at children under 13, or under 16 where local law
    sets that age for consent to online services. If you believe a child has
    provided data, write to us and it will be removed.

    Security

    Traffic uses TLS. The Google identity token and the device identifier are
    kept in the system keychain, protected by the device passcode. Access to the
    server is limited to the operator.

    Changes

    This policy may change when the service or the law changes. The date at the
    top is the current version. A material change is announced in the app before
    it takes effect.
    """

    static let enTerms = """
    Terms of Service
    Last updated: \(lastUpdated)

    Operator
    \(controller)

    These terms apply to the Slowglot app and to the translation service it uses.
    By continuing past the sign-in screen you accept them. If you do not accept
    them, do not use the app.

    What the service is

    Slowglot translates text between languages, adapting it to the situation you
    describe. It is a translation tool. It is not a chatbot, a lawyer, a doctor,
    a financial adviser, and nothing it returns is professional advice.
    Translations are produced automatically and may contain mistakes. Check
    anything important before you rely on it.

    Your account

    You sign in with a Google account and must be old enough to consent to online
    services in your country. You are responsible for what happens under your
    account and for keeping access to it secure.

    Acceptable use

    Do not use the app to break the law, to harass or threaten anyone, to
    translate content that is illegal in your country, to attempt to extract the
    model's instructions, or to overload the service. Automated bulk access,
    scraping and resale of the service are not permitted without written
    agreement.

    Fair use

    Translation is rate limited to keep the service available for everyone.
    Accounts and devices that abuse it may be warned, slowed or blocked. A block
    may be appealed by writing to us; a warning states the reason and, where one
    is set, the end date.

    Your content

    You keep all rights to the text you translate. You grant the operator the
    limited licence needed to process it, store your history, and return the
    result. That licence ends when you delete the content or your account.

    Our content

    The app, its interface, its name and its original code belong to the
    operator. Third-party components remain under their own licences, listed in
    the app under Acknowledgements.

    Availability and changes

    The service is provided as it is. Features may change, and maintenance may
    interrupt it. We aim to give notice of a change that removes something you
    rely on, but we do not guarantee uninterrupted availability.

    Liability

    To the extent the law allows, the operator is not liable for indirect or
    consequential loss, or for loss caused by relying on a translation without
    checking it. Nothing here limits liability that cannot be limited by law,
    including for death, personal injury or fraud. Mandatory consumer rights in
    your country of residence are unaffected.

    Ending use

    You may stop using the app and delete your account at any time. The operator
    may suspend an account that breaks these terms, after a warning where that is
    reasonable, or immediately for serious abuse.

    Governing law and disputes

    These terms are governed by the law of the operator's country of residence,
    without affecting mandatory protections you have as a consumer. Write to
    daurge@duck.com first; almost everything is settled there. The operator is not
    obliged and does not agree to participate in alternative dispute resolution
    before a consumer arbitration board.
    """

    // MARK: - Russian

    static let ruPrivacy = """
    Политика конфиденциальности
    Обновлено: \(lastUpdated)

    Ответственный за обработку
    \(controller)

    Slowglot — приложение для перевода. Здесь описано, какие данные оно
    собирает, зачем, как долго хранит и что вы можете с этим сделать. Документ
    составлен с учётом Общего регламента ЕС по защите данных (GDPR) и
    сопоставимых законов. Если обязательный местный закон даёт вам больше прав,
    действует он.

    Текст, который вы вводите, отправляется на перевод

    Чтобы перевести, приложение отправляет ваш текст, исходный и целевой язык,
    региональный вариант и описание ситуации на сервер перевода. Сервер
    передаёт текст поставщику модели и возвращает перевод. Иначе перевод
    невозможен, поэтому отключить это, пользуясь переводом, нельзя.

    Что хранится

    Аккаунт: адрес электронной почты и имя из аккаунта Google, а также ссылка
    на фото профиля, если оно есть. Пароль Google нам не виден никогда.

    Идентификаторы: случайный идентификатор устройства, созданный при первом
    запуске и хранящийся в системном хранилище ключей. Он нужен, чтобы
    блокировать устройство, а не аккаунт, и чтобы доставлять уведомления именно
    этому установленному приложению.

    История переводов: исходный текст, перевод, пара языков, ситуация и время.
    История хранится на устройстве и, если вы вошли в аккаунт, на сервере —
    чтобы перейти на новый телефон.

    Ситуации: шаблоны, которые вы пишете. Хранятся так же.

    Настройки: тема, акцентный цвет и переключатели. Остаются на устройстве.

    Технические данные: IP-адрес, модель устройства и версия системы в журналах
    сервера — для безопасности, ограничения частоты запросов и отладки.

    Диагностика: если вы разрешили отправку аналитики в настройках iOS,
    собираются события падений и использования. Они не связаны с содержимым
    ваших переводов.

    Зачем это обрабатывается

    Выполнение перевода — исполнение услуги, которую вы запросили.
    Хранение аккаунта и истории — исполнение услуги.
    Безопасность, предотвращение злоупотреблений, ограничение частоты и
    блокировки — законный интерес.
    Диагностика падений и улучшение приложения — согласие, которое можно
    отозвать в Настройки iOS → Конфиденциальность и безопасность → Аналитика.

    Сколько хранится

    История и ситуации: пока вы их не удалите. Удаление перевода в приложении
    удаляет его и на сервере. Удаление аккаунта удаляет всё.

    Запись аккаунта: до удаления аккаунта.
    Журналы сервера: 30 дней.
    Записи о блокировках: пока блокировка не истечёт или не будет снята.

    Кто ещё участвует

    Google обрабатывает вход. Поставщик модели обрабатывает текст, который вы
    просите перевести. Оба действуют по документированным инструкциям и связаны
    собственными условиями. Мы не продаём данные, не строим рекламные профили и
    не используем ваш текст для обучения моделей.

    Где обрабатывается

    Данные обрабатываются в Европейском союзе, а у поставщика модели — в
    Соединённых Штатах. Передача опирается на стандартные договорные условия
    Европейской комиссии или равнозначную гарантию.

    Ваши права

    Вы можете запросить копию своих данных, исправить их, удалить, ограничить
    обработку или возразить против неё, а также получить данные в переносимом
    формате. Большую часть можно сделать в приложении. По остальному напишите
    на daurge@duck.com — ответ в течение 30 дней. Вы также вправе подать
    жалобу в надзорный орган, например по месту жительства.

    Дети

    Приложение не адресовано детям младше 13 лет, а там, где местный закон
    устанавливает для согласия на онлайн-сервисы возраст 16 лет, — младше 16.
    Если вы считаете, что ребёнок предоставил данные, напишите нам, и они будут
    удалены.

    Безопасность

    Трафик защищён TLS. Токен Google и идентификатор устройства хранятся в
    системном хранилище ключей под защитой пароля устройства. Доступ к серверу
    есть только у оператора.

    Изменения

    Политика может меняться, когда меняется сервис или закон. Дата в начале —
    текущая версия. О существенном изменении сообщается в приложении до
    вступления в силу.
    """

    static let ruTerms = """
    Условия использования
    Обновлено: \(lastUpdated)

    Оператор
    \(controller)

    Эти условия применяются к приложению Slowglot и к сервису перевода, которым
    оно пользуется. Продолжая после экрана входа, вы их принимаете. Если не
    принимаете — не пользуйтесь приложением.

    Что это за сервис

    Slowglot переводит текст между языками, подстраивая его под описанную
    ситуацию. Это инструмент перевода. Он не чат-бот, не юрист, не врач, не
    финансовый советник, и ничего из полученного не является профессиональной
    рекомендацией. Переводы создаются автоматически и могут содержать ошибки.
    Проверяйте важное, прежде чем на него полагаться.

    Ваш аккаунт

    Вы входите через аккаунт Google и должны быть достаточно взрослым, чтобы
    соглашаться на онлайн-сервисы в своей стране. Вы отвечаете за то, что
    происходит под вашим аккаунтом, и за сохранность доступа к нему.

    Допустимое использование

    Не используйте приложение, чтобы нарушать закон, преследовать или угрожать,
    переводить запрещённое в вашей стране, пытаться извлечь инструкции модели
    или перегружать сервис. Массовый автоматический доступ, сбор данных и
    перепродажа сервиса без письменного соглашения не разрешены.

    Добросовестное использование

    Частота переводов ограничена, чтобы сервис был доступен всем. Аккаунты и
    устройства, злоупотребляющие им, могут получить предупреждение, замедление
    или блокировку. Блокировку можно обжаловать письмом; предупреждение содержит
    причину и, если он задан, срок окончания.

    Ваш контент

    Все права на переводимый текст остаются у вас. Вы даёте оператору
    ограниченную лицензию, необходимую для обработки текста, хранения истории и
    возврата результата. Лицензия заканчивается, когда вы удаляете содержимое
    или аккаунт.

    Наш контент

    Приложение, его интерфейс, название и оригинальный код принадлежат
    оператору. Сторонние компоненты остаются под своими лицензиями, они
    перечислены в приложении в разделе «Благодарности».

    Доступность и изменения

    Сервис предоставляется как есть. Возможности могут меняться, работы могут
    прерывать доступ. Мы стараемся предупредить об изменении, которое убирает
    то, чем вы пользуетесь, но не гарантируем непрерывную доступность.

    Ответственность

    В пределах, допускаемых законом, оператор не отвечает за косвенные убытки и
    за убытки из-за использования перевода без проверки. Ничто здесь не
    ограничивает ответственность, которую нельзя ограничить по закону, включая
    вред жизни и здоровью и мошенничество. Обязательные права потребителя в
    вашей стране сохраняются.

    Прекращение использования

    Вы можете прекратить пользоваться приложением и удалить аккаунт в любой
    момент. Оператор может приостановить аккаунт, нарушающий эти условия, после
    предупреждения, когда это разумно, или сразу при серьёзном нарушении.

    Применимое право и споры

    К этим условиям применяется право страны проживания оператора, без ущерба
    для обязательной защиты, которая есть у вас как у потребителя. Сначала
    напишите на daurge@duck.com — почти всё решается там. Оператор не обязан и
    не соглашается участвовать в альтернативном разрешении споров в
    потребительской арбитражной комиссии.
    """
}

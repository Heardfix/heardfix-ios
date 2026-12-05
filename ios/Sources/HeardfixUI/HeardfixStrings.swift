import HeardfixCore

/// The texts of the screens. French and English ship, word for word those of
/// the Flutter plugin; an app replaces some, or adds a language, with its own.
public struct HeardfixStrings: Sendable {
    public var bugForm: FormStrings
    public var featureForm: FormStrings
    public var titleLabel: String
    public var titleError: String
    public var emailLabel: String
    public var emailError: String
    public var addFromGallery: String
    /// The switch that sends the screenshot with the report.
    public var attachScreenshot: String
    public var screenshot: String
    public var attachmentsSection: String
    /// Under the title of the attachments: what a report takes at most.
    public var attachmentsLimits: String
    /// The photos picked beyond the 3 images of a report, which the form
    /// leaves out, the screenshot counted when it is included.
    public var photosLeftOut: @Sendable (_ count: Int, _ screenshotIncluded: Bool) -> String
    /// Under the switch of the screenshot, off while 3 photos are attached.
    public var screenshotNoRoom: String
    public var notifyByEmail: String
    public var photo: String
    public var removePhoto: String
    public var viewPhoto: String
    public var photoEditor: PhotoEditorStrings
    public var video: VideoStrings
    public var attachedInformation: String
    public var attachedInformationHint: String
    public var versionLabel: String
    public var deviceLabel: String
    public var systemLabel: String
    public var languageLabel: String
    public var installationIdLabel: String
    public var batteryLabel: String
    public var freeMemoryLabel: String
    public var freeStorageLabel: String
    public var installedLabel: String
    public var updatedLabel: String
    public var technicalLogSummary: @Sendable (_ lines: Int, _ errors: Int) -> String
    public var submit: String
    public var tooManyReports: String
    public var rateLimited: String
    public var notAccepted: String
    public var stopShakeOffer: String
    public var shakeTurnedOff: String
    public var reportTileTitle: String
    public var reportTileSubtitle: String
    public var shakeSettingTitle: String
    public var shakeSettingDescription: String
    public var bugDone: DoneStrings
    public var featureDone: DoneStrings
    public var severalDoneTitle: String
    public var severalDoneMessage: String
    public var doneDismiss: String
    public var doneUpdate: String
    public var close: String

    /// The texts that differ between reporting a problem and suggesting an idea.
    public struct FormStrings: Sendable {
        public var kindLabel: String
        public var formTitle: String
        public var intro: String
        public var descriptionLabel: String
        public var descriptionError: String
        public var emailHelper: String
        public var sent: String
        public var queued: String
        public var failed: String
    }

    public struct VideoStrings: Sendable {
        /// How to get a video of the problem, with the screen recorder.
        public var hint: String
        /// Shown while the video is compressed, e.g. "Preparing the video: 42%".
        public var preparing: @Sendable (_ percent: Int) -> String
        public var attached: String
        /// Added to the sent message: the video follows the report.
        public var uploading: String
        public var remove: String
        public var tooLong: String
        public var tooLarge: String
        public var unreadable: String
    }

    public struct PhotoEditorStrings: Sendable {
        public var edit, discard, undo, redo, done: String
        public var draw, mask, crop, text: String
        public var drawHint, maskHint, cropHint, textHint: String
        /// The label of the field where the user types the text to add.
        public var textEntry: String
        public var erase, eraseHint: String
        /// Removes every retouch, as one step to undo.
        public var reset: String
        public var confirmDiscardTitle, keepEditing, confirmDiscard: String
        public var thinLine, mediumLine, thickLine: String
        public var red, yellow, blue, black: String
    }

    public struct DoneStrings: Sendable {
        public var title: String
        public var message: String
    }

    public func form(for kind: ReportKind) -> FormStrings {
        kind == .bug ? bugForm : featureForm
    }

    /// The texts of `languageCode`, among those of the app first, English when
    /// neither the app nor the SDK has it.
    public static func forLanguage(_ languageCode: String, translations: [String: HeardfixStrings] = [:]) -> HeardfixStrings {
        let code = String(languageCode.prefix { $0 != "-" && $0 != "_" }).lowercased()
        return translations[code] ?? defaults[code] ?? en
    }

    public static let defaults: [String: HeardfixStrings] = ["en": en, "fr": fr]

    public static let en = HeardfixStrings(
        bugForm: FormStrings(
            kindLabel: "A problem",
            formTitle: "Report a problem",
            intro: "Tell us what does not work.",
            descriptionLabel: "What happened?",
            descriptionError: "Please describe the problem (5000 characters at most)",
            emailHelper: "To let you know once the problem is solved",
            sent: "Thank you, your report has been sent.",
            queued: "No connection: your report will be sent automatically.",
            failed: "Your report could not be sent. Please contact us another way."
        ),
        featureForm: FormStrings(
            kindLabel: "An idea",
            formTitle: "Suggest an idea",
            intro: "Tell us what you are missing.",
            descriptionLabel: "What would you like?",
            descriptionError: "Please describe your idea (5000 characters at most)",
            emailHelper: "To let you know once it is available",
            sent: "Thank you, your suggestion has been sent.",
            queued: "No connection: your suggestion will be sent automatically.",
            failed: "Your suggestion could not be sent. Please contact us another way."
        ),
        titleLabel: "Title",
        titleError: "Between 3 and 120 characters",
        emailLabel: "Email",
        emailError: "Invalid email address",
        addFromGallery: "Add from gallery",
        attachScreenshot: "Include the screenshot",
        screenshot: "Screenshot",
        attachmentsSection: "Photos or video (optional)",
        attachmentsLimits: "3 photos and 1 video of 3 minutes at most",
        photosLeftOut: { count, screenshotIncluded in
            let photos = count == 1 ? "1 photo was" : "\(count) photos were"
            return "\(photos) not added: a report takes 3 photos at most\(screenshotIncluded ? ", the screenshot included" : "")."
        },
        screenshotNoRoom: "To include the screenshot, remove a photo: a report takes 3 photos at most, the screenshot included.",
        notifyByEmail: "Let me know by email once it is sorted",
        photo: "Photo",
        removePhoto: "Remove photo",
        viewPhoto: "View photo",
        photoEditor: PhotoEditorStrings(
            edit: "Edit", discard: "Discard", undo: "Undo", redo: "Redo", done: "Done",
            draw: "Draw", mask: "Hide", crop: "Crop", text: "Text",
            drawHint: "Draw on the photo to point at the problem.",
            maskHint: "Drag over what must stay hidden: the photo under it turns into large blocks, your drawings and texts stay.",
            cropHint: "Drag the corners or the edges of the frame, or the frame itself.",
            textHint: "Tap the photo to add a text. Drag a text to move it, its handle to resize it, tap it again to change it.",
            textEntry: "Text to add",
            erase: "Eraser",
            eraseHint: "Touch or drag over a drawing, a text or a hidden area to remove it.",
            reset: "Remove every retouch",
            confirmDiscardTitle: "Discard your retouches?", keepEditing: "Keep editing", confirmDiscard: "Discard",
            thinLine: "Thin line", mediumLine: "Medium line", thickLine: "Thick line",
            red: "Red", yellow: "Yellow", blue: "Blue", black: "Black"
        ),
        video: VideoStrings(
            hint: "To show the problem, record your phone screen, then add that video here.",
            preparing: { percent in "Preparing the video: \(percent)%" },
            attached: "Video attached",
            uploading: "The video finishes sending in the background.",
            remove: "Remove the video",
            tooLong: "This video lasts more than 3 minutes: choose a shorter one.",
            tooLarge: "This video is still over 40 MB once compressed: choose a shorter one.",
            unreadable: "This video could not be prepared: choose another one."
        ),
        attachedInformation: "Attached information",
        attachedInformationHint: "Sent with your message to help us understand it.",
        versionLabel: "Version",
        deviceLabel: "Device",
        systemLabel: "System",
        languageLabel: "Language",
        installationIdLabel: "Installation id",
        batteryLabel: "Battery",
        freeMemoryLabel: "Free memory (MB)",
        freeStorageLabel: "Free storage (MB)",
        installedLabel: "Installed",
        updatedLabel: "Updated",
        technicalLogSummary: { lines, errors in
            "Technical log: \(lines) \(lines == 1 ? "line" : "lines"), \(errors) \(errors == 1 ? "error" : "errors")"
        },
        submit: "Send",
        tooManyReports: "Too many reports; contact the developer of the site.",
        rateLimited: "Too many messages sent for now: yours will be sent automatically in a while.",
        notAccepted: "Sending is paused for this app: your message will be sent automatically later.",
        stopShakeOffer: "Stop offering this when I shake",
        shakeTurnedOff: "Got it, shaking your phone won't open this form anymore. To bring it back, turn on “Shake to report” in the settings.",
        reportTileTitle: "A problem or an idea?",
        reportTileSubtitle: "Tell us what does not work or what you are missing",
        shakeSettingTitle: "Shake to report",
        shakeSettingDescription: "Shake the phone to report a problem",
        bugDone: DoneStrings(
            title: "Fixed!",
            message: "Thanks for reporting it! The problem is fixed in the latest version of the app: update it to get the fix, if you have not already."
        ),
        featureDone: DoneStrings(
            title: "It is here!",
            message: "Thanks for the idea! Your suggestion is available in the latest version of the app: update it to try it, if you have not already."
        ),
        severalDoneTitle: "Good news!",
        severalDoneMessage: "Thanks for your reports! What you reported is fixed or available in the latest version of the app: update it to get it, if you have not already.",
        doneDismiss: "Great",
        doneUpdate: "Update the app",
        close: "Close"
    )

    public static let fr = HeardfixStrings(
        bugForm: FormStrings(
            kindLabel: "Un problème",
            formTitle: "Signaler un problème",
            intro: "Dites-nous ce qui ne marche pas.",
            descriptionLabel: "Que s'est-il passé ?",
            descriptionError: "Décrivez le problème (5000 caractères maximum)",
            emailHelper: "Pour vous prévenir une fois le problème résolu",
            sent: "Merci, votre signalement a été envoyé.",
            queued: "Pas de connexion : votre signalement sera envoyé automatiquement.",
            failed: "Votre signalement n'a pas pu être envoyé. Contactez-nous par un autre moyen."
        ),
        featureForm: FormStrings(
            kindLabel: "Une idée",
            formTitle: "Proposer une idée",
            intro: "Dites-nous ce qui vous manque.",
            descriptionLabel: "Que souhaitez-vous ?",
            descriptionError: "Décrivez votre idée (5000 caractères maximum)",
            emailHelper: "Pour vous prévenir une fois disponible",
            sent: "Merci, votre suggestion a été envoyée.",
            queued: "Pas de connexion : votre suggestion sera envoyée automatiquement.",
            failed: "Votre suggestion n'a pas pu être envoyée. Contactez-nous par un autre moyen."
        ),
        titleLabel: "Titre",
        titleError: "Entre 3 et 120 caractères",
        emailLabel: "E-mail",
        emailError: "Adresse e-mail invalide",
        addFromGallery: "Ajouter depuis la galerie",
        attachScreenshot: "Joindre la capture d'écran",
        screenshot: "Capture d'écran",
        attachmentsSection: "Photos ou vidéo (facultatif)",
        attachmentsLimits: "3 photos et 1 vidéo de 3 minutes au plus",
        photosLeftOut: { count, screenshotIncluded in
            let photos = count > 1 ? "\(count) photos n'ont pas été ajoutées" : "1 photo n'a pas été ajoutée"
            return "\(photos) : un signalement prend 3 photos au plus\(screenshotIncluded ? ", capture d'écran comprise" : "")."
        },
        screenshotNoRoom: "Pour joindre la capture d'écran, retirez une photo : un signalement prend 3 photos au plus, capture d'écran comprise.",
        notifyByEmail: "Me prévenir par email quand c'est réglé",
        photo: "Photo",
        removePhoto: "Retirer la photo",
        viewPhoto: "Voir la photo",
        photoEditor: PhotoEditorStrings(
            edit: "Retoucher", discard: "Abandonner", undo: "Défaire", redo: "Rétablir", done: "Terminé",
            draw: "Dessiner", mask: "Masquer", crop: "Recadrer", text: "Texte",
            drawHint: "Dessinez sur la photo pour montrer le problème.",
            maskHint: "Faites glisser sur ce qui doit rester caché : la photo dessous devient de gros carrés, vos dessins et textes restent.",
            cropHint: "Faites glisser les coins ou les bords du cadre, ou le cadre lui-même.",
            textHint: "Touchez la photo pour ajouter un texte. Faites glisser un texte pour le déplacer, sa poignée pour l'agrandir, touchez-le à nouveau pour le modifier.",
            textEntry: "Texte à ajouter",
            erase: "Gomme",
            eraseHint: "Touchez ou faites glisser sur un dessin, un texte ou une zone masquée pour l'effacer.",
            reset: "Tout effacer",
            confirmDiscardTitle: "Abandonner vos retouches ?", keepEditing: "Continuer", confirmDiscard: "Abandonner",
            thinLine: "Trait fin", mediumLine: "Trait moyen", thickLine: "Trait épais",
            red: "Rouge", yellow: "Jaune", blue: "Bleu", black: "Noir"
        ),
        video: VideoStrings(
            hint: "Pour montrer le problème, enregistrez l'écran de votre téléphone, puis ajoutez cette vidéo ici.",
            preparing: { percent in "Préparation de la vidéo : \(percent) %" },
            attached: "Vidéo jointe",
            uploading: "La vidéo finit de s'envoyer en arrière-plan.",
            remove: "Retirer la vidéo",
            tooLong: "Cette vidéo dure plus de 3 minutes : choisissez-en une plus courte.",
            tooLarge: "Cette vidéo dépasse encore 40 Mo une fois compressée : choisissez-en une plus courte.",
            unreadable: "Cette vidéo n'a pas pu être préparée : choisissez-en une autre."
        ),
        attachedInformation: "Informations jointes",
        attachedInformationHint: "Envoyées avec votre message pour nous aider à le comprendre.",
        versionLabel: "Version",
        deviceLabel: "Appareil",
        systemLabel: "Système",
        languageLabel: "Langue",
        installationIdLabel: "Identifiant d'installation",
        batteryLabel: "Batterie",
        freeMemoryLabel: "Mémoire libre (Mo)",
        freeStorageLabel: "Stockage libre (Mo)",
        installedLabel: "Installée le",
        updatedLabel: "Mise à jour le",
        technicalLogSummary: { lines, errors in
            "Journal technique : \(lines) \(lines > 1 ? "lignes" : "ligne"), \(errors) \(errors > 1 ? "erreurs" : "erreur")"
        },
        submit: "Envoyer",
        tooManyReports: "Trop de signalements ; contactez le développeur du site.",
        rateLimited: "Trop de messages envoyés pour le moment : le vôtre partira tout seul dans un moment.",
        notAccepted: "L'envoi est suspendu pour cette app : votre message partira tout seul plus tard.",
        stopShakeOffer: "Ne plus proposer quand je secoue",
        shakeTurnedOff: "C'est noté, secouer le téléphone n'ouvrira plus ce formulaire. Pour le remettre, activez « Secouer pour signaler » dans les réglages.",
        reportTileTitle: "Un problème ou une idée ?",
        reportTileSubtitle: "Dites-nous ce qui ne marche pas ou ce qui vous manque",
        shakeSettingTitle: "Secouer pour signaler",
        shakeSettingDescription: "Secouez le téléphone pour signaler un problème",
        bugDone: DoneStrings(
            title: "C'est corrigé !",
            message: "Merci de l'avoir signalé ! Le problème est corrigé dans la dernière version de l'app : si ce n'est pas déjà fait, mettez-la à jour pour en profiter."
        ),
        featureDone: DoneStrings(
            title: "C'est disponible !",
            message: "Merci pour l'idée ! Votre suggestion est disponible dans la dernière version de l'app : si ce n'est pas déjà fait, mettez-la à jour pour l'essayer."
        ),
        severalDoneTitle: "Bonne nouvelle !",
        severalDoneMessage: "Merci pour vos signalements ! Ce que vous avez signalé est corrigé ou disponible dans la dernière version de l'app : si ce n'est pas déjà fait, mettez-la à jour pour en profiter.",
        doneDismiss: "Super",
        doneUpdate: "Mettre à jour l'app",
        close: "Fermer"
    )
}

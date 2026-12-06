/// True when a native failure [kind] is a final verdict on the image itself
/// (it will never decode), as opposed to an I/O error, a timeout or a missing
/// native library, which say nothing about the image.
bool isCoverImageVerdict(String? kind) =>
    kind == 'corrupt' || kind == 'unsupported' || kind == 'tooLarge';

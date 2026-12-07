import UIKit
import RevCore

/// In-keyboard emoji browser. Third-party keyboards cannot open Apple’s emoji keyboard,
/// so this panel reuses RevCore search + frecency instead of inserting `:` into the field.
final class EmojiPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UISearchBarDelegate {
    var onSelect: ((String) -> Void)?
    var onDismiss: (() -> Void)?

    private let blurView: UIVisualEffectView
    private let searchBar = UISearchBar()
    private let collectionView: UICollectionView
    private let closeButton = UIButton(type: .system)
    private var results: [Emoji] = []
    private let search: EmojiSearch
    private let usage: UsageStore
    private let skinTone: SkinTone

    init(search: EmojiSearch, usage: UsageStore, skinTone: SkinTone = .none) {
        self.search = search
        self.usage = usage
        self.skinTone = skinTone
        blurView = UIVisualEffectView(
            effect: KeyboardTheme.makePanelEffect(style: UITraitCollection.current.userInterfaceStyle)
        )
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 4
        layout.minimumLineSpacing = 8
        layout.sectionInset = UIEdgeInsets(top: 8, left: 10, bottom: 12, right: 10)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        blurView.translatesAutoresizingMaskIntoConstraints = false
        blurView.clipsToBounds = true
        blurView.layer.cornerRadius = KeyboardTheme.panelCornerRadius
        blurView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        addSubview(blurView)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setTitle("ABC", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        blurView.contentView.addSubview(closeButton)

        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "Search emoji"
        searchBar.delegate = self
        searchBar.autocapitalizationType = .none
        searchBar.returnKeyType = .search
        blurView.contentView.addSubview(searchBar)

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.reuseID)
        blurView.contentView.addSubview(collectionView)

        NSLayoutConstraint.activate([
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),

            closeButton.leadingAnchor.constraint(equalTo: blurView.contentView.leadingAnchor, constant: 12),
            closeButton.topAnchor.constraint(equalTo: blurView.contentView.topAnchor, constant: 10),
            closeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),

            searchBar.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 4),
            searchBar.trailingAnchor.constraint(equalTo: blurView.contentView.trailingAnchor, constant: -8),
            searchBar.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),

            collectionView.leadingAnchor.constraint(equalTo: blurView.contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: blurView.contentView.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 6),
            collectionView.bottomAnchor.constraint(equalTo: blurView.contentView.bottomAnchor),
        ])

        reload(query: "")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func reload(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let recent = search.search("", limit: 48).map(\.emoji)
            if recent.isEmpty {
                results = Array(search.store.emoji.prefix(160))
            } else {
                var seen = Set(recent.map(\.emoji))
                var merged = recent
                for emoji in search.store.emoji where seen.insert(emoji.emoji).inserted {
                    merged.append(emoji)
                    if merged.count >= 160 { break }
                }
                results = merged
            }
        } else {
            results = search.search(trimmed, limit: 200).map(\.emoji)
        }
        collectionView.reloadData()
    }

    @objc private func closeTapped() {
        onDismiss?()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        reload(query: searchText)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        results.count
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: EmojiCell.reuseID,
            for: indexPath
        ) as! EmojiCell
        cell.setEmoji(results[indexPath.item].rendered(tone: skinTone))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let emoji = results[indexPath.item].rendered(tone: skinTone)
        usage.record(emoji)
        usage.flush()
        onSelect?(emoji)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        CGSize(width: 40, height: 40)
    }
}

private final class EmojiCell: UICollectionViewCell {
    static let reuseID = "EmojiCell"
    private let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFit
        contentView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 28),
            imageView.heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func setEmoji(_ value: String) {
        imageView.image = KeyboardTheme.emojiImage(value, pointSize: 28)
        accessibilityLabel = value
    }
}

# このMODについて
Lua部分はGemini,Claudeが,Python部分は私(saradaabura)が作成しました。
minecloniaやminetestで日本語を打つことができる看板が追加されるMODです。  

[![ContentDB](https://content.luanti.org/packages/saradaabura/jp_signs/shields/title/)](https://content.luanti.org/packages/saradaabura/jp_signs/)  

# 動作確認
- Mineclonia 0.120.1
- Luanti 5.15 x64
- Luanti dev-5.16
- Luanti 5.18.1
# 問題
2.0.5では、特に問題ありませんが、確認された場合はissuesに送ってください。

# To Do
- 対応する文字を増やす
- バリエーションを増やす(看板自体のテクスチャ)
- フォント変更に対応

# 使い方
### とりあえず使いたい方は,,,
- ContentDBで"jp_signs"と検索、インストール
- ワールド設定でこのModを有効にする
### ワールド内では
- クリエイティブでは、インベントリから取り出す
- サバイバルでは木材(板材?)を9つ作業台で並べて作成。16個手に入る

### 太字、カラー指定
この看板では、<b>タグ、カラーコードによる、装飾に対応しています。詳しくは[仕様](spec.md)を確認してください。

### 他の文字にも対応させたい場合
- このリポジトリをクローンする。
- texture_generate_Program内のmain.pyを編集し、追加したい文字入れる(main.py要参照)
- main.pyを実行する
- texture_generate_Program/textures内の画像データをtextures(modの,リポジトリ直下の)にコピーする(カレントディレクトリがtexture_generate_Programの場合)
- texturesフォルダ,init.lua mod_confを一つのフォルダにまとめる(以下のような構成)
```
jp_signs
|
|--textures(コピーされた)
|--init.lua
|--mod.conf
```
- Luanti内のmodsフォルダにjp_signsをコピーする
- ワールド設定でこのmodを有効にする

**試していないのでわからないですが、これによって他の文字(=日本語以外の文字。ハングルとか)にも対応できるかもしれないです。**

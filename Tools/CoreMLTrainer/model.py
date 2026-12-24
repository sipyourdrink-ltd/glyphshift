"""The layout classifier: a CNN and a small Transformer over the first 20 characters, averaged.

Input: character numbers, 0 for padding and unknown characters. Output: one score per class.
Attention is written out in basic operations because Core ML Tools can convert those.
"""

import math

import torch
from torch import nn

INPUT_LENGTH = 20


class SelfAttention(nn.Module):
    def __init__(self, width, heads, dropout):
        super().__init__()
        self.heads, self.size = heads, width // heads
        self.project = nn.Linear(width, 3 * width)
        self.output = nn.Linear(width, width)
        self.dropout = nn.Dropout(dropout)

    def forward(self, x):
        q, k, v = (
            part.view(-1, INPUT_LENGTH, self.heads, self.size).transpose(1, 2) for part in self.project(x).chunk(3, dim=-1)
        )
        weights = torch.softmax(torch.matmul(q, k.transpose(-2, -1)) / math.sqrt(self.size), dim=-1)
        mixed = torch.matmul(self.dropout(weights), v).transpose(1, 2)
        return self.output(mixed.contiguous().view(-1, INPUT_LENGTH, self.heads * self.size))


class EncoderLayer(nn.Module):
    def __init__(self, width, heads, inner, dropout):
        super().__init__()
        self.attention = SelfAttention(width, heads, dropout)
        self.feed = nn.Sequential(nn.Linear(width, inner), nn.GELU(), nn.Dropout(dropout), nn.Linear(inner, width))
        self.norm1, self.norm2 = nn.LayerNorm(width), nn.LayerNorm(width)
        self.dropout = nn.Dropout(dropout)

    def forward(self, x):
        x = self.norm1(x + self.dropout(self.attention(x)))
        return self.norm2(x + self.dropout(self.feed(x)))


class Transformer(nn.Module):
    def __init__(self, characters, classes, width=128, heads=8, layers=4, inner=512, dropout=0.2):
        super().__init__()
        self.embedding = nn.Embedding(characters, width, padding_idx=0)
        position = torch.arange(INPUT_LENGTH).float().unsqueeze(1)
        rate = torch.exp(torch.arange(0, width, 2).float() * (-math.log(10000.0) / width))
        encoding = torch.zeros(1, INPUT_LENGTH, width)
        encoding[0, :, 0::2], encoding[0, :, 1::2] = torch.sin(position * rate), torch.cos(position * rate)
        self.register_buffer("encoding", encoding)
        self.layers = nn.Sequential(*(EncoderLayer(width, heads, inner, dropout) for _ in range(layers)))
        self.head = nn.Sequential(nn.Dropout(dropout), nn.Linear(width, width // 2), nn.GELU(), nn.Linear(width // 2, classes))

    def forward(self, x):
        return self.head(self.layers(self.embedding(x) + self.encoding).mean(dim=1))


class Convolutions(nn.Module):
    def __init__(self, characters, classes, width=128, hidden=384):
        super().__init__()
        self.embedding = nn.Embedding(characters, width, padding_idx=0)
        self.scales = nn.ModuleList(nn.Conv1d(width, hidden // 4, size, padding=size // 2) for size in (2, 3, 4, 5))
        self.narrow = nn.Conv1d(hidden, hidden, 3, padding=1)
        self.wide = nn.Conv1d(hidden, hidden, 5, padding=2)
        self.deep = nn.Conv1d(hidden * 2, hidden, 3, padding=1)
        self.norm1, self.norm2, self.norm3 = nn.BatchNorm1d(hidden), nn.BatchNorm1d(hidden * 2), nn.BatchNorm1d(hidden)
        self.act = nn.GELU()
        self.head = nn.Sequential(
            nn.Dropout(0.4), nn.Linear(hidden * 2, hidden), nn.GELU(),
            nn.Dropout(0.4), nn.Linear(hidden, hidden // 2), nn.GELU(), nn.Linear(hidden // 2, classes),
        )

    def forward(self, x):
        x = self.embedding(x).permute(0, 2, 1)
        x = self.norm1(torch.cat([self.act(scale(x))[:, :, :INPUT_LENGTH] for scale in self.scales], dim=1))
        x = self.norm2(torch.cat([self.act(self.narrow(x)), self.act(self.wide(x))], dim=1))
        x = self.norm3(self.act(self.deep(x)))
        return self.head(torch.cat([x.amax(dim=2), x.mean(dim=2)], dim=1))


class LayoutClassifier(nn.Module):
    """`characters` counts the padding too."""

    def __init__(self, characters, classes):
        super().__init__()
        self.cnn = Convolutions(characters, classes)
        self.transformer = Transformer(characters, classes)
        self.balance = nn.Parameter(torch.tensor(0.0))

    def forward(self, x):
        share = torch.sigmoid(self.balance)
        return share * self.cnn(x) + (1 - share) * self.transformer(x)

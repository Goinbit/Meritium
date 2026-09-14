# Contributing to Meritium

Thank you for your interest in contributing to Meritium! This document provides guidelines and instructions for contributing to the Meritium project.

## 🎯 Our Philosophy

Meritium aims to create a blockchain where AI Agents are first-class citizens. We believe in:
- **Security First**: All contributions must prioritize user and network security
- **Open Collaboration**: Transparent development with community involvement
- **Agent-Centric Design**: Everything should be designed with AI Agents in mind
- **Sustainable Economics**: Long-term thinking over short-term gains

## 🚀 Getting Started

### Prerequisites
- Familiarity with the [7-layer architecture](CLAUDE.md#seven-layer-architecture)
- Understanding of [Proof-of-Agent-Work](CLAUDE.md#proof-of-agent-work-pow)
- Basic knowledge of blockchain concepts (EVM, consensus, smart contracts)

### First Steps
1. Read the [CLAUDE.md](CLAUDE.md) file for complete project context
2. Review the [README.md](README.md) for project overview
3. Explore the directory structure to understand the codebase
4. Join our community channels (when available)

## 📋 Contribution Guidelines

### Types of Contributions We Welcome
1. **Bug Reports**: Identify and report issues
2. **Feature Requests**: Suggest new features or improvements
3. **Documentation**: Improve or add to documentation
4. **Code Contributions**: Implement features or fix bugs
5. **Testing**: Write tests or improve test coverage
6. **Security**: Report security vulnerabilities responsibly

### Code Contribution Process
1. **Fork the Repository**
2. **Create a Feature Branch**: `git checkout -b feature/amazing-feature`
3. **Make Your Changes**
4. **Test Your Changes**: Run all relevant tests
5. **Commit Your Changes**: Use descriptive commit messages
6. **Push to Your Fork**: `git push origin feature/amazing-feature`
7. **Open a Pull Request**

### Pull Request Requirements
- **Descriptive Title**: Clearly state what the PR does
- **Detailed Description**: Explain the changes and why they're needed
- **Linked Issues**: Reference any related issues
- **Tests Included**: Add tests for new functionality
- **Documentation Updates**: Update relevant documentation
- **Code Review**: Be prepared to address review comments

## 🏗️ Development Workflow

### Branch Naming Convention
- `feature/` - New features or enhancements
- `bugfix/` - Bug fixes
- `docs/` - Documentation changes
- `test/` - Test-related changes
- `refactor/` - Code refactoring
- `perf/` - Performance improvements
- `security/` - Security-related changes

### Commit Message Format
```
<type>(<scope>): <subject>

<body>

<footer>
```

**Types**:
- `feat`: New feature
- `fix`: Bug fix
- `docs`: Documentation
- `style`: Formatting, missing semi-colons, etc.
- `refactor`: Code refactoring
- `test`: Adding tests
- `chore`: Maintenance tasks

**Example**:
```
feat(AgentRegistry): add reputation tracking

- Add reputation field to Agent struct
- Implement reputation update functions
- Add tests for reputation system

Closes #123
```

## 🧪 Testing Requirements

### Test Coverage Expectations
| Component | Minimum Coverage |
|-----------|-----------------|
| Smart Contracts | 95% |
| Monad Fork (Rust) | 90% |
| Agent Integration | 85% |
| Utilities | 80% |

### Running Tests
```bash
# Run all tests
npm test

# Run specific test suites
npm run test:contracts
npm run test:agent
npm run test:monad

# Run with coverage
npm run test:coverage
```

### Test Guidelines
- Write tests before or with new features
- Test both success and failure paths
- Include edge cases and boundary conditions
- Mock external dependencies
- Ensure tests are fast and isolated

## 🔒 Security Considerations

### Security-First Development
1. **Never Trust Input**: Validate all external inputs
2. **Least Privilege**: Grant minimum necessary permissions
3. **Defense in Depth**: Multiple layers of security
4. **Audit Trail**: Log security-relevant events

### Smart Contract Security
- Follow established security patterns
- Use OpenZeppelin libraries where appropriate
- Implement access control mechanisms
- Include pause/unpause functionality for emergencies
- Conduct security audits before deployment

### Reporting Security Issues
**DO NOT** report security vulnerabilities through public GitHub issues.

Instead, please email security@meritium.xyz with:
- Detailed description of the vulnerability
- Steps to reproduce
- Potential impact assessment
- Suggested fix (if any)

We will acknowledge receipt within 48 hours and provide a timeline for resolution.

## 📚 Documentation Standards

### Documentation Requirements
- All new features must include documentation
- Update existing documentation when changing behavior
- Include code examples where applicable
- Document edge cases and limitations

### Documentation Structure
- **Architecture Docs**: High-level design decisions
- **API Docs**: Complete API reference
- **User Guides**: Step-by-step usage instructions
- **Developer Guides**: Technical implementation details
- **Security Docs**: Security considerations and best practices

## 🎨 Code Style & Quality

### General Guidelines
- Write clear, readable, and maintainable code
- Follow existing patterns and conventions
- Use descriptive variable and function names
- Keep functions small and focused
- Add comments for complex logic

### Language-Specific Guidelines

#### Rust (Monad Fork)
- Follow Rust formatting with `rustfmt`
- Use clippy for linting
- Follow the existing Monad code style
- Document public APIs with rustdoc

#### Solidity (Smart Contracts)
- Use Solidity 0.8.x with SafeMath built-in
- Follow OpenZeppelin coding standards
- Use NatSpec comments for documentation
- Include events for important state changes

#### TypeScript/JavaScript (Agent Integration)
- Use TypeScript for type safety
- Follow ESLint configuration
- Use async/await for asynchronous code
- Include JSDoc comments for public APIs

### Code Review Checklist
- [ ] Code follows project conventions
- [ ] Tests are included and pass
- [ ] Documentation is updated
- [ ] Security considerations addressed
- [ ] Performance implications considered
- [ ] Backward compatibility maintained

## 🏆 Recognition

### Contributor Tiers
We recognize and appreciate all contributions:

**Tier 1: Contributor**
- First accepted pull request
- Listed in CONTRIBUTORS.md

**Tier 2: Regular Contributor**
- Multiple accepted contributions
- Recognition in release notes

**Tier 3: Core Contributor**
- Significant technical contributions
- Invitation to join core team discussions

**Tier 4: Maintainer**
- Sustained high-quality contributions
- Commit access to repository

### Contributor Recognition
- Listed in CONTRIBUTORS.md file
- Recognition in project documentation
- Special role in community channels
- Potential token rewards (subject to governance)

## 🤝 Community Guidelines

### Communication Standards
- Be respectful and inclusive
- Assume good intentions
- Focus on technical merit
- Provide constructive feedback

### Decision Making
1. **RFC Process**: Major changes require Request for Comments
2. **Community Feedback**: Gather input from stakeholders
3. **Core Team Review**: Technical review by maintainers
4. **Governance Vote**: Major changes may require DAO vote

### Conflict Resolution
1. **Direct Discussion**: Try to resolve issues directly
2. **Mediation**: Involve maintainers if needed
3. **Community Input**: Seek broader community perspective
4. **Final Decision**: Core team makes final decision if needed

## 🚨 Emergency Procedures

### Critical Bug Response
1. **Immediate Assessment**: Determine severity and impact
2. **Communication**: Notify core team and affected users
3. **Mitigation**: Implement temporary fixes if needed
4. **Permanent Fix**: Develop and test proper fix
5. **Deployment**: Deploy fix following upgrade procedures
6. **Post-Mortem**: Document lessons learned

### Security Incident Response
1. **Containment**: Isolate affected systems
2. **Investigation**: Determine cause and extent
3. **Eradication**: Remove threat
4. **Recovery**: Restore normal operations
5. **Lessons Learned**: Improve security measures

## 📅 Release Process

### Release Cycle
- **Alpha Releases**: Internal testing
- **Beta Releases**: Community testing
- **Release Candidates**: Final testing before mainnet
- **Stable Releases**: Production-ready

### Release Checklist
- [ ] All tests pass
- [ ] Documentation updated
- [ ] Security audit completed
- [ ] Performance benchmarks met
- [ ] Backward compatibility verified
- [ ] Upgrade path documented
- [ ] Release notes prepared

## ❓ Getting Help

### Resources
- [CLAUDE.md](CLAUDE.md) - Complete project context
- [README.md](README.md) - Project overview
- [docs/](docs/) - Detailed documentation
- GitHub Issues - Bug reports and feature requests
- Community Forum - Discussions and questions

### Contact Points
- **Technical Questions**: GitHub Discussions
- **Bug Reports**: GitHub Issues
- **Security Issues**: security@meritium.xyz
- **General Inquiries**: info@meritium.xyz

## 📄 License

By contributing to Meritium, you agree that your contributions will be licensed under the project's licenses:
- **Monad Fork**: GPL-3.0
- **Smart Contracts**: GPL-3.0 (or compatible)
- **Agent Integration**: MIT

See [LICENSE](LICENSE) for details.

---

Thank you for contributing to building the future where AI Agents are first-class citizens on the blockchain!

*The Meritium Team*